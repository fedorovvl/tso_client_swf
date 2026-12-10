package GUI.GAME
{
    import BuffSystem.cBuff;
    import Communication.VO.dBuffVO;
    import Communication.VO.dUniqueID;
    import Enums.LOCA_GROUP;
    import GUI.Loca.cLocaManager;
    import Interface.cGameInterface;
    import Specialists.cSpecialist;
    import Specialists.cSpecialistGroupStarItem;
    import flash.events.Event;
    import flash.events.EventDispatcher;

    /**
     * Dispatched after the favorites of the current player have changed.
     */
    [Event(name="favoritesChanged", type="flash.events.Event")]

    /**
     * Favorites of the star menu, kept separately for every player.
     *
     * Item identity: specialists by unique id, specialist groups by slot index,
     * buffs by buff type and resource name (stacks of the same buff share one entry).
     * Storage format: { "player_<id>" | "default": { "<item key>": true } }.
     */
    public class cStarMenuFavoritesManager extends EventDispatcher
    {
        public static const FAVORITES_CHANGED:String = "favoritesChanged";

        // Text ids. A text of the game localisation (group LABELS) with the same id wins over the table below.
        internal static const TEXT_FAVORITES:String = "Favorites";
        internal static const TEXT_ADD_TO_FAVORITES:String = "AddToFavorites";
        internal static const TEXT_REMOVE_FROM_FAVORITES:String = "RemoveFromFavorites";

        private static const SPECIALIST_KEY_PREFIX:String = "spec:";
        private static const GROUP_KEY_PREFIX:String = "group:";
        private static const BUFF_KEY_PREFIX:String = "buff:";
        private static const PLAYER_BUCKET_PREFIX:String = "player_";
        private static const DEFAULT_BUCKET:String = "default";
        private static const FALLBACK_LANGUAGE:String = "en";
        private static const TEXTS:Object = createTexts();

        private static var sInstance:cStarMenuFavoritesManager;

        private var mStorage:IStarMenuFavoritesStorage;
        private var mPlayerIdProvider:Function;
        private var mFavorites:Object;
        private var mHasPendingWrite:Boolean = false;

        public function cStarMenuFavoritesManager(enforcer:cSingletonEnforcer, storage:IStarMenuFavoritesStorage,
            playerIdProvider:Function)
        {
            super();
            if (enforcer == null)
            {
                throw new Error("cStarMenuFavoritesManager is a singleton, use getInstance()");
            }
            mStorage = storage;
            mPlayerIdProvider = playerIdProvider;
            mFavorites = sanitize(storage.read());
        }

        public static function getInstance():cStarMenuFavoritesManager
        {
            if (sInstance == null)
            {
                sInstance = new cStarMenuFavoritesManager(new cSingletonEnforcer(), new cStarMenuFavoritesStorage(),
                    getCurrentPlayerId);
            }
            return sInstance;
        }

        /**
         * Creates a separate instance with its own dependencies (unit tests).
         */
        internal static function createInstance(storage:IStarMenuFavoritesStorage,
            playerIdProvider:Function):cStarMenuFavoritesManager
        {
            return new cStarMenuFavoritesManager(new cSingletonEnforcer(), storage, playerIdProvider);
        }

        /**
         * Returns the persistent key of a star menu item or null if the item cannot be a favorite.
         */
        public static function getItemKey(item:Object):String
        {
            if (item is cSpecialist)
            {
                var uniqueId:dUniqueID = (item as cSpecialist).GetUniqueID();
                return dUniqueID.isEmpty(uniqueId) ? null : SPECIALIST_KEY_PREFIX + uniqueId.toKeyString();
            }
            if (item is cSpecialistGroupStarItem)
            {
                var groupIndex:int = (item as cSpecialistGroupStarItem).groupIndex;
                return groupIndex < 0 ? null : GROUP_KEY_PREFIX + groupIndex;
            }
            if (item is cBuff)
            {
                var buff:cBuff = item as cBuff;
                return createBuffKey(buff.GetType(), buff.GetResourceName_string());
            }
            if (item is dBuffVO)
            {
                var buffVO:dBuffVO = item as dBuffVO;
                return createBuffKey(buffVO.buffName_string, buffVO.resourceName_string);
            }
            return null;
        }

        public static function canBeFavorite(item:Object):Boolean
        {
            return getItemKey(item) != null;
        }

        public function isFavorite(item:Object):Boolean
        {
            var key:String = getItemKey(item);
            return key != null && isFavoriteKey(key);
        }

        /**
         * Sets the favorite state of an item. Returns true if the state has changed.
         */
        public function setFavorite(item:Object, favorite:Boolean):Boolean
        {
            var key:String = getItemKey(item);
            return key != null && setFavoriteKey(key, favorite);
        }

        /**
         * Toggles the favorite state of an item and returns the new state.
         */
        public function toggleFavorite(item:Object):Boolean
        {
            var key:String = getItemKey(item);
            if (key == null)
            {
                return false;
            }
            var favorite:Boolean = !isFavoriteKey(key);
            setFavoriteKey(key, favorite);
            return favorite;
        }

        /**
         * Reloads favorites from storage so changes made by other client windows take effect.
         */
        public function reload():void
        {
            if (mHasPendingWrite)
            {
                return;
            }
            var persisted:Object = mStorage.read();
            if (persisted != null)
            {
                mFavorites = sanitize(persisted);
            }
        }

        public static function getFavoritesLabel():String
        {
            return getText(TEXT_FAVORITES);
        }

        public static function getAddFavoriteToolTip():String
        {
            return getText(TEXT_ADD_TO_FAVORITES);
        }

        public static function getRemoveFavoriteToolTip():String
        {
            return getText(TEXT_REMOVE_FROM_FAVORITES);
        }

        /**
         * Returns the text in the given language (e.g. "ru-RU") or, without a language, in the game language.
         */
        internal static function getText(textId:String, language:String = null):String
        {
            if (language == null)
            {
                var loca:cLocaManager = cLocaManager.GetInstance();
                if (loca.IsInitialized())
                {
                    var gameText:String = loca.GetTextPure(LOCA_GROUP.LABELS, textId);
                    if (gameText != null && gameText.length > 0)
                    {
                        return gameText;
                    }
                    language = loca.getSelectedLanguage();
                }
            }
            var translations:Object = TEXTS[textId];
            if (translations == null)
            {
                return textId;
            }
            var text:String = translations[getLanguageCode(language)];
            return text != null ? text : translations[FALLBACK_LANGUAGE];
        }

        internal static function getLanguageCode(language:String):String
        {
            return language != null && language.length >= 2 ? language.substr(0, 2).toLowerCase() : FALLBACK_LANGUAGE;
        }

        private function isFavoriteKey(key:String):Boolean
        {
            var bucket:Object = mFavorites[getBucketKey()];
            return bucket != null && bucket[key] === true;
        }

        private function setFavoriteKey(key:String, favorite:Boolean):Boolean
        {
            var bucketKey:String = getBucketKey();
            var bucket:Object = mFavorites[bucketKey];
            var current:Boolean = bucket != null && bucket[key] === true;
            if (current == favorite)
            {
                return false;
            }
            if (!mHasPendingWrite)
            {
                var persisted:Object = mStorage.read();
                if (persisted != null)
                {
                    mFavorites = sanitize(persisted);
                }
            }
            bucket = mFavorites[bucketKey];
            if (favorite)
            {
                if (bucket == null)
                {
                    bucket = {};
                    mFavorites[bucketKey] = bucket;
                }
                bucket[key] = true;
            }
            else if (bucket != null)
            {
                delete bucket[key];
                if (isEmpty(bucket))
                {
                    delete mFavorites[bucketKey];
                }
            }
            // A failed write is logged by the storage; the in-memory state stays valid for the session.
            mHasPendingWrite = !mStorage.write(mFavorites);
            dispatchEvent(new Event(FAVORITES_CHANGED));
            return true;
        }

        private function getBucketKey():String
        {
            var playerId:int = mPlayerIdProvider();
            return playerId > 0 ? PLAYER_BUCKET_PREFIX + playerId : DEFAULT_BUCKET;
        }

        private static function getCurrentPlayerId():int
        {
            var ui:cGameInterface = global.ui;
            return ui != null && ui.mCurrentPlayer != null ? ui.mCurrentPlayer.GetPlayerId() : 0;
        }

        private static function createBuffKey(buffType:String, resourceName:String):String
        {
            if (buffType == null || buffType.length == 0)
            {
                return null;
            }
            return BUFF_KEY_PREFIX + buffType + ":" + (resourceName != null ? resourceName : "");
        }

        /**
         * Copies only well-formed entries, so damaged storage data cannot break the star menu.
         */
        private static function sanitize(data:Object):Object
        {
            var favorites:Object = {};
            if (data == null || typeof data != "object")
            {
                return favorites;
            }
            for (var bucketKey:String in data)
            {
                var source:Object = data[bucketKey];
                if (source == null || typeof source != "object")
                {
                    continue;
                }
                var bucket:Object = null;
                for (var itemKey:String in source)
                {
                    if (source[itemKey] === true)
                    {
                        if (bucket == null)
                        {
                            bucket = {};
                        }
                        bucket[itemKey] = true;
                    }
                }
                if (bucket != null)
                {
                    favorites[bucketKey] = bucket;
                }
            }
            return favorites;
        }

        private static function isEmpty(object:Object):Boolean
        {
            for (var key:String in object)
            {
                return false;
            }
            return true;
        }

        private static function createTexts():Object
        {
            var texts:Object = {};
            texts[TEXT_FAVORITES] = {
                "en": "Favorites", "de": "Favoriten", "fr": "Favoris", "ru": "Избранное", "pl": "Ulubione",
                "es": "Favoritos", "it": "Preferiti", "nl": "Favorieten", "cs": "Oblíbené", "pt": "Favoritos"
            };
            texts[TEXT_ADD_TO_FAVORITES] = {
                "en": "Add to Favorites", "de": "Zu Favoriten hinzufügen", "fr": "Ajouter aux favoris",
                "ru": "Добавить в избранное", "pl": "Dodaj do ulubionych", "es": "Añadir a favoritos",
                "it": "Aggiungi ai preferiti", "nl": "Toevoegen aan favorieten", "cs": "Přidat do oblíbených",
                "pt": "Adicionar aos favoritos"
            };
            texts[TEXT_REMOVE_FROM_FAVORITES] = {
                "en": "Remove from Favorites", "de": "Aus Favoriten entfernen", "fr": "Retirer des favoris",
                "ru": "Удалить из избранного", "pl": "Usuń z ulubionych", "es": "Quitar de favoritos",
                "it": "Rimuovi dai preferiti", "nl": "Verwijderen uit favorieten", "cs": "Odebrat z oblíbených",
                "pt": "Remover dos favoritos"
            };
            return texts;
        }
    }
}

class cSingletonEnforcer
{
}
