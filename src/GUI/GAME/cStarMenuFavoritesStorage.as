package GUI.GAME
{
    import flash.net.SharedObject;
    import flash.net.SharedObjectFlushStatus;
    import mx.utils.ObjectUtil;
    import nLib.cLog;

    /**
     * Keeps the star menu favorites in a local SharedObject.
     * The object is bound to the root path, so it does not depend on the location or the name of the SWF.
     */
    public class cStarMenuFavoritesStorage implements IStarMenuFavoritesStorage
    {
        public static const DEFAULT_NAME:String = "tso_star_favorites";

        private static const LOCAL_PATH:String = "/";
        private static const FORMAT_VERSION:int = 1;
        private static const LOG_PREFIX:String = "[StarMenuFavorites] ";

        private var mName:String;
        private var mSharedObject:SharedObject;
        private var mUnavailable:Boolean = false;

        public function cStarMenuFavoritesStorage(name:String = DEFAULT_NAME)
        {
            super();
            mName = name;
        }

        public function read():Object
        {
            var sharedObject:SharedObject = getSharedObject();
            if (sharedObject == null)
            {
                return null;
            }
            if (sharedObject.data.favorites == null)
            {
                migrateLegacyData(sharedObject);
            }
            return sharedObject.data.favorites;
        }

        public function write(favorites:Object):Boolean
        {
            var sharedObject:SharedObject = getSharedObject();
            if (sharedObject == null)
            {
                return false;
            }
            sharedObject.data.version = FORMAT_VERSION;
            sharedObject.data.favorites = favorites;
            return flush(sharedObject);
        }

        private function getSharedObject():SharedObject
        {
            if (mSharedObject == null && !mUnavailable)
            {
                try
                {
                    mSharedObject = SharedObject.getLocal(mName, LOCAL_PATH);
                }
                catch (error:Error)
                {
                    mUnavailable = true;
                    cLog.warning(LOG_PREFIX + "local storage is not available: " + error.message);
                }
            }
            return mSharedObject;
        }

        /**
         * The first version stored the favorites under the default local path (the path of the SWF).
         */
        private function migrateLegacyData(target:SharedObject):void
        {
            try
            {
                var legacy:SharedObject = SharedObject.getLocal(mName);
                if (legacy == target || legacy.data.favorites == null)
                {
                    return;
                }
                target.data.version = FORMAT_VERSION;
                target.data.favorites = ObjectUtil.copy(legacy.data.favorites);
                if (flush(target))
                {
                    legacy.clear();
                }
            }
            catch (error:Error)
            {
                cLog.warning(LOG_PREFIX + "legacy favorites could not be migrated: " + error.message);
            }
        }

        private function flush(sharedObject:SharedObject):Boolean
        {
            try
            {
                if (sharedObject.flush() == SharedObjectFlushStatus.FLUSHED)
                {
                    return true;
                }
                cLog.warning(LOG_PREFIX + "favorites are not saved yet, the storage permission is pending");
            }
            catch (error:Error)
            {
                cLog.warning(LOG_PREFIX + "favorites could not be saved: " + error.message);
            }
            return false;
        }
    }
}
