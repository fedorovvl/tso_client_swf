package GUI.GAME
{
    import BuffSystem.cBuff;
    import Communication.VO.dBuffVO;
    import Communication.VO.dUniqueID;
    import Specialists.cSpecialistGroupStarItem;
    import flash.events.Event;
    import flash.filesystem.File;
    import flash.filesystem.FileMode;
    import flash.filesystem.FileStream;
    import flash.net.SharedObject;
    import flash.net.SharedObjectFlushStatus;
    import flash.utils.getTimer;

    /**
     * Unit tests of the star menu favorites: manager (with its texts) and persistent storage.
     * Phase "restart" runs in a second process and checks the data stored by phase "main".
     */
    public class StarMenuFavoritesTests
    {
        public static const PHASE_MAIN:String = "main";
        public static const PHASE_RESTART:String = "restart";
        public static const PHASE_APP_ID_CHANGE:String = "appid-change";

        private static const PLAYER_ID:int = 42;
        private static const RESTART_STORAGE:String = "tso_star_favorites_test_restart";
        private static const RESTART_ROTATED_STORAGE:String = "tso_star_favorites_test_restart_rotated";
        private static const RESTART_V1_STORAGE:String = "tso_star_favorites_test_restart_v1";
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
            if (phase == PHASE_APP_ID_CHANGE)
            {
                test("storage: favorites survive AIR application id rotation", testAppIdRotationPersistence);
            }
            else if (phase == PHASE_RESTART)
            {
                test("storage: favorites survive a restart", testRestartPersistence);
                test("storage: v1 SharedObject favorites are migrated after a restart", testRestartV1Migration);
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
                test("multi-account and multi-window writes do not overwrite each other", testMultiWindowAndAccountMerge);
                test("texts: languages and fallback", testTexts);
                test("texts: game localisation not loaded", testTextsWithoutLoca);
                test("storage: file round trip in application directory", testFileStorage);
                test("storage: fallback directory is migrated into application directory", testFallbackMigration);
                test("storage: v1 SharedObject data is migrated to file", testSharedObjectV1Migration);
                test("storage: legacy data is migrated to file", testLegacyMigration);
                test("storage: damaged file and legacy data do not break the manager", testDamagedFileAndLegacyData);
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

        private function testMultiWindowAndAccountMerge():void
        {
            var name:String = "tso_star_favorites_test_merge_" + new Date().time;
            var storage1:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
            var storage2:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
            var storage1Window2:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
            var managerPlayer1:cStarMenuFavoritesManager = createManager(storage1, 101);
            var managerPlayer2:cStarMenuFavoritesManager = createManager(storage2, 202);
            var managerPlayer1Win2:cStarMenuFavoritesManager = createManager(storage1Window2, 101);
            try
            {
                check(managerPlayer1.setFavorite(createGroup(1), true), "player 1 adds favorite");
                check(managerPlayer2.setFavorite(createBuffVO("AddResource", "Wood"), true), "player 2 adds favorite");
                check(managerPlayer1Win2.setFavorite(createGroup(2), true), "second window of player 1 adds favorite");

                var reloaded1:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(name), 101);
                var reloaded2:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(name), 202);
                check(reloaded1.isFavorite(createGroup(1)), "player 1 keeps first favorite after player 2 write");
                check(reloaded1.isFavorite(createGroup(2)), "player 1 keeps second window favorite");
                check(reloaded2.isFavorite(createBuff("AddResource", "Wood")), "player 2 favorite preserved");

                managerPlayer1.reload();
                check(managerPlayer1.isFavorite(createGroup(2)), "reload brings in favorites from other window");
            }
            finally
            {
                deleteTestStorage(name);
            }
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

        private function testFileStorage():void
        {
            var name:String = "tso_star_favorites_test_" + new Date().time;
            var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
            try
            {
                check(storage.read() == null, "nothing stored at start");
                check(storage.write({player_42: {"group:1": true}}), "write succeeds");
                var file:File = storage.storageFile;
                check(file != null && file.exists, "storage file created");
                var appDir:String = new File(File.applicationDirectory.nativePath).nativePath;
                checkEqual(new File(appDir).resolvePath(name + ".json").nativePath, file.nativePath,
                    "stored directly in applicationDirectory");
                var appIdRoot:String = new File(File.applicationStorageDirectory.nativePath).parent.nativePath;
                check(file.nativePath.indexOf(appIdRoot) == -1, "stored outside the per-AppID AIR directory");
                note("file: " + file.nativePath);

                var raw:Object = JSON.parse(readUtf8(file));
                checkEqual(1, raw.version, "format version");
                checkEqual('{"player_42":{"group:1":true}}', canonical(raw.favorites), "stored favorites");

                var reopened:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
                checkEqual('{"player_42":{"group:1":true}}', canonical(reopened.read()), "reopened storage reads favorites");
            }
            finally
            {
                deleteTestStorage(name);
            }
        }

        private function testFallbackMigration():void
        {
            var name:String = "tso_star_favorites_test_fb_" + new Date().time;
            var primaryDir:File = File.createTempDirectory();
            var fallbackDir:File = File.createTempDirectory();
            try
            {
                var fallbackFile:File = fallbackDir.resolvePath(name + ".json");
                writeUtf8(fallbackFile, '{"version":1,"favorites":{"player_42":{"group:4":true}}}');
                var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name, primaryDir, fallbackDir);
                var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
                check(manager.isFavorite(createGroup(4)), "fallback favorite migrated");
                check(primaryDir.resolvePath(name + ".json").exists, "written into primary application directory");
                check(!fallbackFile.exists, "fallback file cleaned up after migration");
            }
            finally
            {
                try { primaryDir.deleteDirectory(true); } catch (e1:Error) {}
                try { fallbackDir.deleteDirectory(true); } catch (e2:Error) {}
            }
        }

        private function testSharedObjectV1Migration():void
        {
            var name:String = "tso_star_favorites_test_v1_" + new Date().time;
            var v1:SharedObject = SharedObject.getLocal(name, "/");
            try
            {
                v1.data.version = 1;
                v1.data.favorites = {player_42: {"group:6": true}};
                checkEqual(SharedObjectFlushStatus.FLUSHED, v1.flush(), "v1 SharedObject data stored");

                var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
                var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
                check(manager.isFavorite(createGroup(6)), "v1 SharedObject favorite is migrated");
                check(storage.storageFile != null && storage.storageFile.exists, "migrated into JSON file");
                checkEqual(0, findSharedObjectFiles(name).length, "old v1 SharedObject removed after migration");
            }
            finally
            {
                v1.clear();
                deleteTestStorage(name);
            }
        }

        private function testLegacyMigration():void
        {
            var name:String = "tso_star_favorites_test_legacy_" + new Date().time;
            var legacy:SharedObject = SharedObject.getLocal(name);
            try
            {
                legacy.data.favorites = {player_42: {"group:7": true}};
                checkEqual(SharedObjectFlushStatus.FLUSHED, legacy.flush(), "legacy data stored like the first version did");
                note("legacy file: " + findSharedObjectFiles(name).join(", "));

                var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
                var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
                check(manager.isFavorite(createGroup(7)), "legacy favorite is available");
                check(legacy.data.favorites == null, "legacy data is removed");
                check(storage.storageFile != null && storage.storageFile.exists, "data moved to JSON file");
                checkEqual(0, findSharedObjectFiles(name).length, "legacy .sol file removed");
            }
            finally
            {
                legacy.clear();
                deleteTestStorage(name);
            }
        }

        private function testDamagedFileAndLegacyData():void
        {
            var name:String = "tso_star_favorites_test_damaged_" + new Date().time;
            var legacy:SharedObject = SharedObject.getLocal(name);
            try
            {
                legacy.data.favorites = "broken";
                checkEqual(SharedObjectFlushStatus.FLUSHED, legacy.flush(), "damaged legacy data stored");

                var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(name);
                var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
                check(!manager.isFavorite(createGroup(1)), "damaged legacy data is ignored");

                writeUtf8(storage.storageFile, "{not valid json");
                var brokenFileManager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(name), PLAYER_ID);
                check(!brokenFileManager.isFavorite(createGroup(1)), "corrupted JSON file is ignored");
                checkEqual(true, brokenFileManager.toggleFavorite(createGroup(2)), "toggle works after corrupted JSON");
                checkEqual('{"player_42":{"group:2":true}}', canonical(new cStarMenuFavoritesStorage(name).read()), "only valid data is stored");
            }
            finally
            {
                legacy.clear();
                deleteTestStorage(name);
            }
        }

        private function prepareRestart():void
        {
            deleteTestStorage(RESTART_STORAGE);
            deleteTestStorage(RESTART_ROTATED_STORAGE);
            deleteTestStorage(RESTART_V1_STORAGE);
            deleteTestStorage(RESTART_LEGACY_STORAGE);

            var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_STORAGE), PLAYER_ID);
            check(manager.setFavorite(createGroup(5), true), "group stored");
            check(manager.setFavorite(createBuffVO("AddResource", "Wood"), true), "buff stored");

            var rotatedManager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_ROTATED_STORAGE), PLAYER_ID);
            check(rotatedManager.setFavorite(createGroup(11), true), "rotated group stored");
            check(rotatedManager.setFavorite(createBuffVO("ProductivityBuff", null), true), "rotated buff stored");

            var v1:SharedObject = SharedObject.getLocal(RESTART_V1_STORAGE, "/");
            v1.data.version = 1;
            v1.data.favorites = {player_42: {"group:8": true}};
            checkEqual(SharedObjectFlushStatus.FLUSHED, v1.flush(), "v1 data stored");

            var legacy:SharedObject = SharedObject.getLocal(RESTART_LEGACY_STORAGE);
            legacy.data.favorites = {player_42: {"group:9": true}};
            checkEqual(SharedObjectFlushStatus.FLUSHED, legacy.flush(), "legacy data stored");
        }

        private function testRestartPersistence():void
        {
            try
            {
                var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_STORAGE), PLAYER_ID);
                check(manager.isFavorite(createGroup(5)), "group favorite restored");
                check(manager.isFavorite(createBuff("AddResource", "Wood")), "buff favorite restored");
                check(!manager.isFavorite(createGroup(6)), "no other favorites");
            }
            finally
            {
                deleteTestStorage(RESTART_STORAGE);
            }
        }

        private function testAppIdRotationPersistence():void
        {
            try
            {
                var manager:cStarMenuFavoritesManager = createManager(new cStarMenuFavoritesStorage(RESTART_ROTATED_STORAGE), PLAYER_ID);
                check(manager.isFavorite(createGroup(11)), "group favorite restored across AppID rotation");
                check(manager.isFavorite(createBuff("ProductivityBuff", null)), "buff favorite restored across AppID rotation");
                check(!manager.isFavorite(createGroup(6)), "no unexpected favorites");
            }
            finally
            {
                deleteTestStorage(RESTART_ROTATED_STORAGE);
            }
        }

        private function testRestartV1Migration():void
        {
            try
            {
                var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(RESTART_V1_STORAGE);
                var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
                check(manager.isFavorite(createGroup(8)), "v1 SharedObject favorite restored after restart");
                check(storage.storageFile != null && storage.storageFile.exists, "migrated to file after restart");
                checkEqual(0, findSharedObjectFiles(RESTART_V1_STORAGE).length, "v1 SharedObject cleared");
            }
            finally
            {
                deleteTestStorage(RESTART_V1_STORAGE);
            }
        }

        private function testRestartMigration():void
        {
            try
            {
                var storage:cStarMenuFavoritesStorage = new cStarMenuFavoritesStorage(RESTART_LEGACY_STORAGE);
                var manager:cStarMenuFavoritesManager = createManager(storage, PLAYER_ID);
                check(manager.isFavorite(createGroup(9)), "legacy favorite restored");
                check(SharedObject.getLocal(RESTART_LEGACY_STORAGE).data.favorites == null, "legacy data removed");
                check(storage.storageFile != null && storage.storageFile.exists, "migrated to JSON file");
                checkEqual(0, findSharedObjectFiles(RESTART_LEGACY_STORAGE).length, "legacy .sol removed");
            }
            finally
            {
                deleteTestStorage(RESTART_LEGACY_STORAGE);
            }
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

        private static function deleteTestStorage(name:String):void
        {
            try
            {
                SharedObject.getLocal(name, "/").clear();
            }
            catch (e1:Error)
            {
            }
            try
            {
                SharedObject.getLocal(name).clear();
            }
            catch (e2:Error)
            {
            }
            try
            {
                var file:File = new cStarMenuFavoritesStorage(name).storageFile;
                if (file != null && file.exists)
                {
                    file.deleteFile();
                }
            }
            catch (e3:Error)
            {
            }
        }

        private static function readUtf8(file:File):String
        {
            var stream:FileStream = new FileStream();
            try
            {
                stream.open(file, FileMode.READ);
                return stream.readUTFBytes(stream.bytesAvailable);
            }
            finally
            {
                stream.close();
            }
            return null;
        }

        private static function writeUtf8(file:File, content:String):void
        {
            if (file.parent != null && !file.parent.exists)
            {
                file.parent.createDirectory();
            }
            var stream:FileStream = new FileStream();
            try
            {
                stream.open(file, FileMode.WRITE);
                stream.writeUTFBytes(content);
            }
            finally
            {
                stream.close();
            }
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
