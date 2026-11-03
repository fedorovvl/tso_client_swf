package GUI.GAME
{
    import BuffSystem.cBuff;
    import Communication.VO.dBuffVO;
    import Communication.VO.dUniqueID;
    import Specialists.cSpecialistGroupStarItem;
    import flash.events.Event;
    import flash.filesystem.File;
    import flash.net.SharedObject;
    import flash.net.SharedObjectFlushStatus;
    import flash.utils.getTimer;

    /**
     * Unit tests of the star menu favorites: manager (with its texts) and SharedObject storage.
     * Phase "restart" runs in a second process and checks the data stored by phase "main".
     */
    public class StarMenuFavoritesTests
    {
        public static const PHASE_MAIN:String = "main";
        public static const PHASE_RESTART:String = "restart";

        private static const PLAYER_ID:int = 42;
        private static const RESTART_STORAGE:String = "tso_star_favorites_test_restart";
        private static const RESTART_LEGACY_STORAGE:String = "tso_star_favorites_test_restart_legacy";
        private static const SKIP_ERROR_ID:int = 990001;

        private var mLines:Vector.<String> = new Vector.<String>();
        private var mFailures:Vector.<String>;
        private var mNotes:Vector.<String>;
        private var mPassed:int = 0;
        private var mFailed:int = 0;
        private var mSkipped:int = 0;

        public function run(phase:String):int
        {
            mLines.push("phase: " + phase);
            if (phase == PHASE_RESTART)
            {
                test("storage: favorites survive a restart", testRestartPersistence);
                test("storage: legacy favorites are migrated after a restart", testRestartMigration);
            }
            else
            {
                test("item keys", testItemKeys);
                test("toggle, setFavorite and change events", testToggleAndEvents);
                test("buff stacks and buff VOs share one entry", testSharedBuffKey);
                test("favorites are kept per player", testPlayerBuckets);
                test("reading does not write, empty buckets are removed", testEmptyBuckets);
                test("state is restored from the storage", testRestoreFromStorage);
                test("damaged storage data is ignored", testDamagedData);
                test("texts: languages and fallback", testTexts);
                test("texts: game localisation not loaded", testTextsWithoutLoca);
                test("storage: SharedObject round trip and location", testSharedObjectStorage);
                test("storage: legacy data is migrated", testLegacyMigration);
                test("storage: damaged legacy data does not break the manager", testDamagedLegacyData);
                test("storage: prepare the restart check", prepareRestart);
                test("performance: isFavorite", testPerformance);
            }
            mLines.push("passed: " + mPassed + ", failed: " + mFailed + ", skipped: " + mSkipped);
            return mFailed;
        }

        public function get report():String
        {
            return mLines.join("\r\n");
        }

        // ---- manager ----

        private function testItemKeys():void
        {
            checkEqual("spec:12.345", cStarMenuFavoritesManager.getItemKey(new TestSpecialist(dUniqueID.Create(12, 345))), "specialist");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(new TestSpecialist(null)), "specialist without id");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(new TestSpecialist(dUniqueID.Create(0, 0))), "specialist with empty id");
            checkEqual("group:3", cStarMenuFavoritesManager.getItemKey(createGroup(3)), "specialist group");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(createGroup(-1)), "group without slot");
            checkEqual("buff:AddResource:Wood", cStarMenuFavoritesManager.getItemKey(createBuff("AddResource", "Wood")), "buff");
            checkEqual("buff:ProductivityBuff:", cStarMenuFavoritesManager.getItemKey(createBuff("ProductivityBuff", null)), "buff without resource");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(createBuff(null, "Wood")), "buff without type");
            checkEqual("buff:AddResource:Wood", cStarMenuFavoritesManager.getItemKey(createBuffVO("AddResource", "Wood")), "buff VO");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(createBuffVO("", "Wood")), "buff VO without type");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(null), "null");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey(7), "int placeholder of the tile list");
            checkEqual(null, cStarMenuFavoritesManager.getItemKey({buffName_string: "AddResource"}), "plain object");
            check(cStarMenuFavoritesManager.canBeFavorite(createGroup(0)), "group can be a favorite");
            check(!cStarMenuFavoritesManager.canBeFavorite("text"), "string cannot be a favorite");
        }

        private function testToggleAndEvents():void
        {
            var storage:MemoryFavoritesStorage = new MemoryFavoritesStorage();
            var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
            var events:int = 0;
            manager.addEventListener(cStarMenuFavoritesManager.FAVORITES_CHANGED, function (event:Event):void
            {
                events++;
            });
            var item:dBuffVO = createBuffVO("AddResource", "Wood");

            checkEqual("favoritesChanged", cStarMenuFavoritesManager.FAVORITES_CHANGED, "event name used by cStarMenu");
            check(!manager.isFavorite(item), "not a favorite at start");
            checkEqual(true, manager.toggleFavorite(item), "toggle returns the new state");
            check(manager.isFavorite(item), "favorite after toggle");
            checkEqual(1, events, "events after toggle");
            checkEqual(1, storage.writeCount, "writes after toggle");

            checkEqual(false, manager.setFavorite(item, true), "setFavorite without change");
            checkEqual(1, events, "no event without change");
            checkEqual(1, storage.writeCount, "no write without change");

            checkEqual(false, manager.toggleFavorite(item), "second toggle returns the new state");
            check(!manager.isFavorite(item), "not a favorite after second toggle");
            checkEqual(2, events, "events after second toggle");

            checkEqual(false, manager.toggleFavorite(7), "unsupported item");
            checkEqual(false, manager.setFavorite(null, true), "null item");
            checkEqual(2, events, "no events for unsupported items");
            checkEqual(2, storage.writeCount, "no writes for unsupported items");
        }

        private function testSharedBuffKey():void
        {
            var manager:cStarMenuFavoritesManager = createManager(new MemoryFavoritesStorage(), PLAYER_ID);
            manager.setFavorite(createBuff("AddResource", "Wood"), true);
            check(manager.isFavorite(createBuff("AddResource", "Wood")), "other stack of the same buff");
            check(manager.isFavorite(createBuffVO("AddResource", "Wood")), "buff VO of the same buff");
            check(!manager.isFavorite(createBuff("AddResource", "Stone")), "other resource");
            check(!manager.isFavorite(createBuff("FillDeposit", "Wood")), "other buff type");
        }

        private function testPlayerBuckets():void
        {
            var storage:MemoryFavoritesStorage = new MemoryFavoritesStorage();
            var playerId:int = 1;
            var manager:cStarMenuFavoritesManager = cStarMenuFavoritesManager.createInstance(storage, function ():int
            {
                return playerId;
            });
            var group:cSpecialistGroupStarItem = createGroup(2);
            var buff:dBuffVO = createBuffVO("AddResource", "Wood");

            manager.setFavorite(group, true);
            playerId = 2;
            check(!manager.isFavorite(group), "second player does not see the favorites of the first one");
            manager.setFavorite(buff, true);
            playerId = 1;
            check(manager.isFavorite(group) && !manager.isFavorite(buff), "first player keeps own favorites");
            playerId = 0;
            check(!manager.isFavorite(group), "unknown player uses the default bucket");
            manager.setFavorite(buff, true);
            checkEqual('{"default":{"buff:AddResource:Wood":true},"player_1":{"group:2":true},"player_2":{"buff:AddResource:Wood":true}}',
                    canonical(storage.data), "stored data");
        }

        private function testEmptyBuckets():void
        {
            var storage:MemoryFavoritesStorage = new MemoryFavoritesStorage();
            var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
            var group:cSpecialistGroupStarItem = createGroup(1);
            manager.isFavorite(group);
            checkEqual(0, storage.writeCount, "reading does not write");
            manager.setFavorite(group, true);
            manager.setFavorite(group, false);
            checkEqual("{}", canonical(storage.data), "no empty bucket after removing the last favorite");
        }

        private function testRestoreFromStorage():void
        {
            var storage:MemoryFavoritesStorage = new MemoryFavoritesStorage();
            var first:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
            first.setFavorite(createGroup(4), true);
            first.setFavorite(createBuffVO("AddResource", "Wood"), true);

            var second:cStarMenuFavoritesManager = createManager(new MemoryFavoritesStorage(storage.data), PLAYER_ID);
            check(second.isFavorite(createGroup(4)), "group restored");
            check(second.isFavorite(createBuff("AddResource", "Wood")), "buff restored");
            check(!second.isFavorite(createGroup(5)), "nothing else restored");
        }

        private function testDamagedData():void
        {
            var samples:Array = [
                "broken", 42, true, [1, 2, 3], new Date(),
                {player_42: "broken"}, {player_42: 5}, {player_42: null}, {player_42: [true]},
                {player_42: {"group:1": "true", "group:2": 1, "group:4": {}}}
            ];
            for each (var sample:Object in samples)
            {
                var label:String = canonical(sample);
                try
                {
                    var manager:cStarMenuFavoritesManager = createManager(new MemoryFavoritesStorage(sample), PLAYER_ID);
                    check(!manager.isFavorite(createGroup(1)), label + ": invalid entry ignored");
                    manager.toggleFavorite(createGroup(9));
                    check(manager.isFavorite(createGroup(9)), label + ": toggle works");
                }
                catch (error:Error)
                {
                    fail(label + ": " + error.errorID + " " + error.message);
                }
            }
            var mixed:cStarMenuFavoritesManager = createManager(new MemoryFavoritesStorage({player_42: {"group:1": "true", "group:3": true}}), PLAYER_ID);
            check(mixed.isFavorite(createGroup(3)) && !mixed.isFavorite(createGroup(1)), "valid entries next to invalid ones are kept");
        }

        // ---- texts ----

        private function testTexts():void
        {
            var expected:Object = {
                "en-UK": ["Favorites", "Add to Favorites", "Remove from Favorites"],
                "ru-RU": ["Избранное", "Добавить в избранное", "Удалить из избранного"],
                "de-DE": ["Favoriten", "Zu Favoriten hinzufügen", "Aus Favoriten entfernen"],
                "fr-FR": ["Favoris", "Ajouter aux favoris", "Retirer des favoris"],
                "PL": ["Ulubione", "Dodaj do ulubionych", "Usuń z ulubionych"],
                "xx-XX": ["Favorites", "Add to Favorites", "Remove from Favorites"]
            };
            var ids:Array = [cStarMenuFavoritesManager.TEXT_FAVORITES, cStarMenuFavoritesManager.TEXT_ADD_TO_FAVORITES, cStarMenuFavoritesManager.TEXT_REMOVE_FROM_FAVORITES];
            for (var language:String in expected)
            {
                for (var i:int = 0; i < ids.length; i++)
                {
                    checkEqual(expected[language][i], cStarMenuFavoritesManager.getText(ids[i], language), language + " " + ids[i]);
                }
            }
            for each (var code:String in ["es", "it", "nl", "cs", "pt"])
            {
                for each (var id:String in ids)
                {
                    var text:String = cStarMenuFavoritesManager.getText(id, code);
                    check(text != null && text.length > 0 && text != cStarMenuFavoritesManager.getText(id, "en"), code + " " + id + " is translated");
                }
            }
            checkEqual("ru", cStarMenuFavoritesManager.getLanguageCode("ru-RU"), "language code");
            checkEqual("en", cStarMenuFavoritesManager.getLanguageCode(null), "language code of null");
            checkEqual("en", cStarMenuFavoritesManager.getLanguageCode("x"), "language code of a short value");
            checkEqual("Unknown", cStarMenuFavoritesManager.getText("Unknown", "ru-RU"), "unknown text id");
        }

        private function testTextsWithoutLoca():void
        {
            var texts:Array;
            try
            {
                texts = [cStarMenuFavoritesManager.getFavoritesLabel(), cStarMenuFavoritesManager.getAddFavoriteToolTip(),
                        cStarMenuFavoritesManager.getRemoveFavoriteToolTip()];
            }
            catch (error:Error)
            {
                skip("cLocaManager needs the Flex runtime here: " + error.errorID + " " + error.message);
            }
            checkEqual("Favorites|Add to Favorites|Remove from Favorites", texts.join("|"), "English while the localisation is not loaded");
        }

        // ---- storage ----

        private function testSharedObjectStorage():void
        {
            var name:String = "tso_star_favorites_test_" + new Date().time;
            var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
            check(storage.read() == null, "nothing stored at start");
            check(storage.write({player_42: {"group:1": true}}), "write succeeds");
            var raw:SharedObject = SharedObject.getLocal(name, "/");
            checkEqual(1, raw.data.version, "format version");
            checkEqual('{"player_42":{"group:1":true}}', canonical(raw.data.favorites), "stored favorites");
            var files:Array = findSharedObjectFiles(name);
            note("file: " + files.join(", "));
            checkEqual(name + ".sol", files.join(","), "stored in the root of #SharedObjects, independent of the SWF path");
            raw.clear();
            checkEqual(0, findSharedObjectFiles(name).length, "cleanup");
        }

        private function testLegacyMigration():void
        {
            var name:String = "tso_star_favorites_test_legacy_" + new Date().time;
            var legacy:SharedObject = SharedObject.getLocal(name);
            legacy.data.favorites = {player_42: {"group:7": true}};
            checkEqual(SharedObjectFlushStatus.FLUSHED, legacy.flush(), "legacy data stored like the first version did");
            note("legacy file: " + findSharedObjectFiles(name).join(", "));

            var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(name), PLAYER_ID);
            check(manager.isFavorite(createGroup(7)), "legacy favorite is available");
            check(legacy.data.favorites == null, "legacy data is removed");
            var current:SharedObject = SharedObject.getLocal(name, "/");
            checkEqual('{"player_42":{"group:7":true}}', canonical(current.data.favorites), "data moved to the root storage");
            checkEqual(name + ".sol", findSharedObjectFiles(name).join(","), "only the new file is left");
            current.clear();
        }

        private function testDamagedLegacyData():void
        {
            var name:String = "tso_star_favorites_test_damaged_" + new Date().time;
            var legacy:SharedObject = SharedObject.getLocal(name);
            legacy.data.favorites = "broken";
            checkEqual(SharedObjectFlushStatus.FLUSHED, legacy.flush(), "damaged legacy data stored");

            var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(name), PLAYER_ID);
            check(!manager.isFavorite(createGroup(1)), "damaged data is ignored");
            checkEqual(true, manager.toggleFavorite(createGroup(2)), "toggle works");
            var current:SharedObject = SharedObject.getLocal(name, "/");
            checkEqual('{"player_42":{"group:2":true}}', canonical(current.data.favorites), "only valid data is stored");
            current.clear();
            legacy.clear();
            checkEqual(0, findSharedObjectFiles(name).length, "cleanup");
        }

        private function prepareRestart():void
        {
            SharedObject.getLocal(RESTART_STORAGE, "/").clear();
            SharedObject.getLocal(RESTART_LEGACY_STORAGE, "/").clear();
            var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_STORAGE), PLAYER_ID);
            check(manager.setFavorite(createGroup(5), true), "group stored");
            check(manager.setFavorite(createBuffVO("AddResource", "Wood"), true), "buff stored");
            var legacy:SharedObject = SharedObject.getLocal(RESTART_LEGACY_STORAGE);
            legacy.data.favorites = {player_42: {"group:9": true}};
            checkEqual(SharedObjectFlushStatus.FLUSHED, legacy.flush(), "legacy data stored");
        }

        private function testRestartPersistence():void
        {
            var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_STORAGE), PLAYER_ID);
            check(manager.isFavorite(createGroup(5)), "group favorite restored");
            check(manager.isFavorite(createBuff("AddResource", "Wood")), "buff favorite restored");
            check(!manager.isFavorite(createGroup(6)), "no other favorites");
            SharedObject.getLocal(RESTART_STORAGE, "/").clear();
        }

        private function testRestartMigration():void
        {
            var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_LEGACY_STORAGE), PLAYER_ID);
            check(manager.isFavorite(createGroup(9)), "legacy favorite restored");
            check(SharedObject.getLocal(RESTART_LEGACY_STORAGE).data.favorites == null, "legacy data removed");
            checkEqual(RESTART_LEGACY_STORAGE + ".sol", findSharedObjectFiles(RESTART_LEGACY_STORAGE).join(","), "only the new file is left");
            SharedObject.getLocal(RESTART_LEGACY_STORAGE, "/").clear();
        }

        // ---- performance ----

        private function testPerformance():void
        {
            var manager:cStarMenuFavoritesManager = createManager(new MemoryFavoritesStorage(), PLAYER_ID);
            var items:Array = [];
            var i:int;
            for (i = 0; i < 500; i++)
            {
                if (i % 3 == 0)
                {
                    items.push(createGroup(i));
                }
                else if (i % 3 == 1)
                {
                    items.push(createBuffVO("AddResource", "Resource" + i));
                }
                else
                {
                    items.push(new TestSpecialist(dUniqueID.Create(i, 1)));
                }
            }
            for (i = 0; i < items.length; i += 5)
            {
                manager.setFavorite(items[i], true);
            }
            var found:int = 0;
            var started:int = getTimer();
            for (var round:int = 0; round < 200; round++)
            {
                for each (var item:Object in items)
                {
                    if (manager.isFavorite(item))
                    {
                        found++;
                    }
                }
            }
            var elapsed:int = getTimer() - started;
            note("100000 isFavorite calls (200 refreshes of 500 items): " + elapsed + " ms");
            checkEqual(200 * 100, found, "favorites found");
            check(elapsed < 2000, "fast enough");
        }

        // ---- helpers ----

        private function test(name:String, body:Function):void
        {
            mFailures = new Vector.<String>();
            mNotes = new Vector.<String>();
            var started:int = getTimer();
            var skipped:String = null;
            try
            {
                body();
            }
            catch (error:Error)
            {
                if (error.errorID == SKIP_ERROR_ID)
                {
                    skipped = error.message;
                }
                else
                {
                    mFailures.push("unexpected error " + error.errorID + ": " + error.message + "\r\n" + error.getStackTrace());
                }
            }
            var elapsed:int = getTimer() - started;
            if (skipped != null && mFailures.length == 0)
            {
                mSkipped++;
                mLines.push("SKIP  " + name + ": " + skipped);
            }
            else if (mFailures.length == 0)
            {
                mPassed++;
                mLines.push("PASS  " + name + " (" + elapsed + " ms)");
            }
            else
            {
                mFailed++;
                mLines.push("FAIL  " + name);
                for each (var failure:String in mFailures)
                {
                    mLines.push("      - " + failure);
                }
            }
            for each (var line:String in mNotes)
            {
                mLines.push("      " + line);
            }
        }

        private function check(condition:Boolean, message:String):void
        {
            if (!condition)
            {
                mFailures.push(message);
            }
        }

        private function checkEqual(expected:*, actual:*, message:String):void
        {
            if (expected !== actual)
            {
                mFailures.push(message + ": expected <" + expected + "> but was <" + actual + ">");
            }
        }

        private function fail(message:String):void
        {
            mFailures.push(message);
        }

        private function note(message:String):void
        {
            mNotes.push(message);
        }

        private function skip(reason:String):void
        {
            throw new Error(reason, SKIP_ERROR_ID);
        }

        private static function createManager(storage:IStarMenuFavoritesStorage, playerId:int):cStarMenuFavoritesManager
        {
            return cStarMenuFavoritesManager.createInstance(storage, function ():int
            {
                return playerId;
            });
        }

        private static function createGroup(groupIndex:int):cSpecialistGroupStarItem
        {
            var group:cSpecialistGroupStarItem = new cSpecialistGroupStarItem(null, null, "Group", 1, groupIndex);
            group.groupIndex = groupIndex;
            return group;
        }

        private static function createBuff(buffType:String, resourceName:String):cBuff
        {
            return new cBuff(new TestBuffDefinition(buffType, resourceName), dUniqueID.Create(1, 1), 1);
        }

        private static function createBuffVO(buffType:String, resourceName:String):dBuffVO
        {
            var buffVO:dBuffVO = new dBuffVO();
            buffVO.buffName_string = buffType;
            buffVO.resourceName_string = resourceName;
            return buffVO;
        }

        /**
         * Paths of the .sol files with the given name, relative to #SharedObjects of the test application.
         */
        private static function findSharedObjectFiles(name:String):Array
        {
            var root:File = File.applicationStorageDirectory.resolvePath("#SharedObjects");
            var result:Array = [];
            if (root.exists)
            {
                collectFiles(root, root, name + ".sol", result);
            }
            return result;
        }

        private static function collectFiles(root:File, directory:File, fileName:String, result:Array):void
        {
            for each (var file:File in directory.getDirectoryListing())
            {
                if (file.isDirectory)
                {
                    collectFiles(root, file, fileName, result);
                }
                else if (file.name == fileName)
                {
                    result.push(root.getRelativePath(file));
                }
            }
        }

        private static function canonical(value:*):String
        {
            if (value === undefined)
            {
                return "undefined";
            }
            if (value === null)
            {
                return "null";
            }
            if (value is String)
            {
                return '"' + value + '"';
            }
            if (value is Number || value is Boolean)
            {
                return String(value);
            }
            if (value is Date)
            {
                return "Date";
            }
            var parts:Array = [];
            if (value is Array)
            {
                for each (var element:* in value)
                {
                    parts.push(canonical(element));
                }
                return "[" + parts.join(",") + "]";
            }
            var keys:Array = [];
            for (var key:String in value)
            {
                keys.push(key);
            }
            keys.sort();
            for each (key in keys)
            {
                parts.push('"' + key + '":' + canonical(value[key]));
            }
            return "{" + parts.join(",") + "}";
        }
    }
}
