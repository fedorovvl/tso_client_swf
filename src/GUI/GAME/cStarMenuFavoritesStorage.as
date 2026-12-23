package GUI.GAME
{
    import flash.filesystem.File;
    import flash.filesystem.FileMode;
    import flash.filesystem.FileStream;
    import flash.net.SharedObject;
    import flash.net.SharedObjectFlushStatus;
    import mx.utils.ObjectUtil;
    import nLib.cLog;

    /**
     * Keeps the star menu favorites in a JSON file inside the application directory
     * (portable across AIR application id changes, right next to client.swf).
     * Falls back to a user-level directory (%APPDATA%\tso_star_favorites) when the
     * application directory is read-only, or to SharedObject if File APIs are unavailable.
     * Existing SharedObject or fallback-file data is migrated automatically.
     */
    public class cStarMenuFavoritesStorage implements IStarMenuFavoritesStorage
    {
        public static const DEFAULT_NAME:String = "tso_star_favorites";

        private static const FALLBACK_FOLDER:String = "tso_star_favorites";
        private static const FILE_EXTENSION:String = ".json";
        private static const TEMP_SUFFIX:String = ".tmp";
        private static const LOCAL_PATH:String = "/";
        private static const FORMAT_VERSION:int = 1;
        private static const LOG_PREFIX:String = "[StarMenuFavorites] ";

        private var mName:String;
        private var mDirectory:File;
        private var mFallbackDirectory:File;
        private var mPrimaryFile:File;
        private var mFallbackFile:File;
        private var mPrimaryUnavailable:Boolean = false;
        private var mFallbackUnavailable:Boolean = false;
        private var mSharedObject:SharedObject;
        private var mSharedObjectUnavailable:Boolean = false;

        public function cStarMenuFavoritesStorage(name:String = DEFAULT_NAME, directory:File = null,
            fallbackDirectory:File = null)
        {
            super();
            mName = name;
            mDirectory = directory;
            mFallbackDirectory = fallbackDirectory;
        }

        internal function get storageFile():File
        {
            var primary:File = resolvePrimaryFile();
            return primary != null ? primary : resolveFallbackFile();
        }

        public function read():Object
        {
            var primary:File = resolvePrimaryFile();
            if (primary != null && primary.exists)
            {
                return readFromFile(primary);
            }
            var fallback:File = resolveFallbackFile();
            if (fallback != null && fallback.exists)
            {
                var fallbackData:Object = readFromFile(fallback);
                if (fallbackData != null && primary != null)
                {
                    if (writeToFile(primary, fallbackData))
                    {
                        deleteFileQuietly(fallback);
                    }
                    else
                    {
                        mPrimaryUnavailable = true;
                    }
                }
                return fallbackData;
            }
            var migrated:Object = readFromSharedObject();
            if (migrated != null)
            {
                if (write(migrated))
                {
                    clearSharedObject(LOCAL_PATH);
                    clearSharedObject(null);
                }
            }
            return migrated;
        }

        public function write(favorites:Object):Boolean
        {
            var primary:File = resolvePrimaryFile();
            if (primary != null)
            {
                if (writeToFile(primary, favorites))
                {
                    return true;
                }
                mPrimaryUnavailable = true;
            }
            var fallback:File = resolveFallbackFile();
            if (fallback != null)
            {
                return writeToFile(fallback, favorites);
            }
            return writeToSharedObject(favorites);
        }

        private function resolvePrimaryFile():File
        {
            if (mPrimaryFile != null || mPrimaryUnavailable)
            {
                return mPrimaryFile;
            }
            try
            {
                var dir:File = mDirectory != null
                    ? new File(mDirectory.nativePath)
                    : (File.applicationDirectory != null ? new File(File.applicationDirectory.nativePath) : null);
                if (dir != null)
                {
                    mPrimaryFile = dir.resolvePath(mName + FILE_EXTENSION);
                }
                else
                {
                    mPrimaryUnavailable = true;
                }
            }
            catch (error:Error)
            {
                mPrimaryUnavailable = true;
                cLog.warning(LOG_PREFIX + "application directory storage is not available: " + error.message);
            }
            return mPrimaryFile;
        }

        private function resolveFallbackFile():File
        {
            if (mFallbackFile != null || mFallbackUnavailable)
            {
                return mFallbackFile;
            }
            try
            {
                if (mDirectory != null && mFallbackDirectory == null)
                {
                    mFallbackUnavailable = true;
                    return null;
                }
                var dir:File = mFallbackDirectory != null
                    ? new File(mFallbackDirectory.nativePath)
                    : resolveUserSharedDirectory();
                if (dir != null)
                {
                    mFallbackFile = dir.resolvePath(mName + FILE_EXTENSION);
                }
                else
                {
                    mFallbackUnavailable = true;
                }
            }
            catch (error:Error)
            {
                mFallbackUnavailable = true;
                cLog.warning(LOG_PREFIX + "fallback file storage is not available: " + error.message);
            }
            return mFallbackFile;
        }

        private static function resolveUserSharedDirectory():File
        {
            if (File.applicationStorageDirectory != null)
            {
                // app-storage:/ has parent == null; resolve via the OS native path to reach %APPDATA%.
                var appStorage:File = new File(File.applicationStorageDirectory.nativePath);
                var appRoot:File = appStorage.parent;
                var sharedRoot:File = appRoot != null ? appRoot.parent : null;
                if (sharedRoot != null)
                {
                    return sharedRoot.resolvePath(FALLBACK_FOLDER);
                }
            }
            if (File.userDirectory != null)
            {
                return new File(File.userDirectory.nativePath).resolvePath(FALLBACK_FOLDER);
            }
            return null;
        }

        private static function readFromFile(file:File):Object
        {
            var raw:String = null;
            var stream:FileStream = new FileStream();
            try
            {
                stream.open(file, FileMode.READ);
                raw = stream.readUTFBytes(stream.bytesAvailable);
            }
            catch (error:Error)
            {
                cLog.warning(LOG_PREFIX + "favorites file could not be read: " + error.message);
                return null;
            }
            finally
            {
                closeStreamQuietly(stream);
            }
            if (raw == null || raw.length == 0)
            {
                return null;
            }
            try
            {
                var parsed:Object = JSON.parse(raw);
                if (parsed == null || typeof parsed != "object")
                {
                    return null;
                }
                if (parsed.hasOwnProperty("version") && parsed.hasOwnProperty("favorites"))
                {
                    return parsed.favorites;
                }
                return parsed;
            }
            catch (error:Error)
            {
                cLog.warning(LOG_PREFIX + "favorites file is corrupted and ignored: " + error.message);
            }
            return null;
        }

        private static function writeToFile(file:File, favorites:Object):Boolean
        {
            var payload:String;
            try
            {
                payload = JSON.stringify({
                    "version": FORMAT_VERSION,
                    "favorites": favorites
                });
            }
            catch (error:Error)
            {
                cLog.warning(LOG_PREFIX + "favorites could not be serialized: " + error.message);
                return false;
            }
            var tempFile:File = null;
            try
            {
                if (file.parent != null && !file.parent.exists)
                {
                    file.parent.createDirectory();
                }
                tempFile = new File(file.nativePath + "." + new Date().time + "." + int(Math.random() * 100000) + TEMP_SUFFIX);
                writeUtf8(tempFile, payload);
                tempFile.moveTo(file, true);
                return true;
            }
            catch (moveError:Error)
            {
                deleteFileQuietly(tempFile);
                try
                {
                    writeUtf8(file, payload);
                    return true;
                }
                catch (directError:Error)
                {
                    cLog.warning(LOG_PREFIX + "favorites could not be saved: " + directError.message);
                }
            }
            return false;
        }

        private static function writeUtf8(target:File, content:String):void
        {
            var stream:FileStream = new FileStream();
            try
            {
                stream.open(target, FileMode.WRITE);
                stream.writeUTFBytes(content);
            }
            finally
            {
                closeStreamQuietly(stream);
            }
        }

        private static function closeStreamQuietly(stream:FileStream):void
        {
            if (stream != null)
            {
                try
                {
                    stream.close();
                }
                catch (error:Error)
                {
                }
            }
        }

        private static function deleteFileQuietly(target:File):void
        {
            if (target != null)
            {
                try
                {
                    if (target.exists)
                    {
                        target.deleteFile();
                    }
                }
                catch (error:Error)
                {
                }
            }
        }

        private function readFromSharedObject():Object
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

        private function writeToSharedObject(favorites:Object):Boolean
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

        private function clearSharedObject(localPath:String):void
        {
            try
            {
                var sharedObject:SharedObject = localPath != null
                    ? SharedObject.getLocal(mName, localPath)
                    : SharedObject.getLocal(mName);
                if (sharedObject != null && sharedObject.data.favorites != null)
                {
                    sharedObject.clear();
                }
            }
            catch (error:Error)
            {
            }
        }

        private function getSharedObject():SharedObject
        {
            if (mSharedObject == null && !mSharedObjectUnavailable)
            {
                try
                {
                    mSharedObject = SharedObject.getLocal(mName, LOCAL_PATH);
                }
                catch (error:Error)
                {
                    mSharedObjectUnavailable = true;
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
