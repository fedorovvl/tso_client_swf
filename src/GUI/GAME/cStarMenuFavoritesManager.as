package GUI.GAME
{
    import flash.events.Event;
    import flash.events.EventDispatcher;
    import flash.net.SharedObject;
    import GUI.Loca.cLocaManager;
    import Enums.LOCA_GROUP;
    import Specialists.cSpecialist;
    import Specialists.cSpecialistGroupStarItem;
    import BuffSystem.cBuff;
    import Communication.VO.dBuffVO;

    public class cStarMenuFavoritesManager extends EventDispatcher
    {
        private static var sInstance:cStarMenuFavoritesManager;
        private var mSO:SharedObject;
        private var mFavorites:Object = {};

        public static function getInstance():cStarMenuFavoritesManager
        {
            if (sInstance == null)
            {
                sInstance = new cStarMenuFavoritesManager();
            }
            return sInstance;
        }

        public function cStarMenuFavoritesManager()
        {
            load();
        }

        private function getPlayerKey():String
        {
            try
            {
                if (global.ui != null && global.ui.mCurrentPlayer != null)
                {
                    var pid:int = global.ui.mCurrentPlayer.GetPlayerId();
                    if (pid > 0)
                    {
                        return "player_" + pid;
                    }
                }
            }
            catch (e:Error)
            {
            }
            return "default";
        }

        private function getFavoritesDict():Object
        {
            var pKey:String = getPlayerKey();
            if (mFavorites[pKey] == null)
            {
                mFavorites[pKey] = {};
            }
            return mFavorites[pKey];
        }

        private function load():void
        {
            try
            {
                mSO = SharedObject.getLocal("tso_star_favorites");
                if (mSO != null && mSO.data != null && mSO.data.favorites != null)
                {
                    mFavorites = mSO.data.favorites;
                }
                else
                {
                    mFavorites = {};
                }
            }
            catch (e:Error)
            {
                mFavorites = {};
            }
        }

        public function save():void
        {
            try
            {
                if (mSO != null)
                {
                    mSO.data.favorites = mFavorites;
                    mSO.flush();
                }
            }
            catch (e:Error)
            {
            }
        }

        public static function getItemKey(item:Object):String
        {
            if (item == null) return null;
            if (item is cSpecialist)
            {
                var spec:cSpecialist = item as cSpecialist;
                if (spec.GetUniqueID() != null)
                {
                    return "spec:" + spec.GetUniqueID().toKeyString();
                }
                return "spec:" + spec.GetType();
            }
            if (item is cSpecialistGroupStarItem)
            {
                var group:cSpecialistGroupStarItem = item as cSpecialistGroupStarItem;
                return "group:" + group.groupIndex;
            }
            if (item is cBuff)
            {
                var buff:cBuff = item as cBuff;
                var buffType:String = buff.GetType();
                var resName:String = buff.GetResourceName_string();
                return "buff:" + buffType + ":" + (resName != null ? resName : "");
            }
            if (item is dBuffVO)
            {
                var buffVO:dBuffVO = item as dBuffVO;
                return "buff:" + buffVO.buffName_string + ":" + (buffVO.resourceName_string != null ? buffVO.resourceName_string : "");
            }
            return null;
        }

        public function isFavorite(item:Object):Boolean
        {
            var key:String = getItemKey(item);
            if (key == null) return false;
            var dict:Object = getFavoritesDict();
            return dict[key] == true;
        }

        public function toggleFavorite(item:Object):Boolean
        {
            var key:String = getItemKey(item);
            if (key == null) return false;
            var dict:Object = getFavoritesDict();
            if (dict[key] == true)
            {
                delete dict[key];
            }
            else
            {
                dict[key] = true;
            }
            save();
            dispatchEvent(new Event("favoritesChanged"));
            return dict[key] == true;
        }

        public static function getFavoritesLabel():String
        {
            try
            {
                if (cLocaManager.GetInstance().IsInitialized())
                {
                    var text:String = cLocaManager.GetInstance().GetText(LOCA_GROUP.LABELS, "Favorites");
                    if (text != null && text != cLocaManager.UNDEFINED && text.indexOf("[undefined") == -1)
                    {
                        return text;
                    }
                    var lang:String = cLocaManager.GetInstance().getSelectedLanguage();
                    if (lang && lang.toLowerCase().indexOf("ru") == 0)
                    {
                        return "Избранное";
                    }
                    if (lang && lang.toLowerCase().indexOf("de") == 0)
                    {
                        return "Favoriten";
                    }
                    if (lang && lang.toLowerCase().indexOf("fr") == 0)
                    {
                        return "Favoris";
                    }
                }
            }
            catch (e:Error)
            {
            }
            return "Favorites";
        }

        public static function getAddFavoriteToolTip():String
        {
            try
            {
                if (cLocaManager.GetInstance().IsInitialized())
                {
                    var lang:String = cLocaManager.GetInstance().getSelectedLanguage();
                    if (lang && lang.toLowerCase().indexOf("ru") == 0)
                    {
                        return "Добавить в избранное";
                    }
                }
            }
            catch (e:Error)
            {
            }
            return "Add to Favorites";
        }

        public static function getRemoveFavoriteToolTip():String
        {
            try
            {
                if (cLocaManager.GetInstance().IsInitialized())
                {
                    var lang:String = cLocaManager.GetInstance().getSelectedLanguage();
                    if (lang && lang.toLowerCase().indexOf("ru") == 0)
                    {
                        return "Удалить из избранного";
                    }
                }
            }
            catch (e:Error)
            {
            }
            return "Remove from Favorites";
        }
    }
}
