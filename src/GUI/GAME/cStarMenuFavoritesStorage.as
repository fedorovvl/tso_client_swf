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
     * Keeps the star menu favorites in a JSON file outside the per-AppID AIR storage folder,
     * so favorites survive restarts even when a launcher rotates the AIR application id.
     * Existing SharedObject data is migrated automatically; SharedObject remains as fallback
     * when the filesystem API is unavailable.
     */
    public class cStarMenuFavoritesStorage implements IStarMenuFavoritesStorage
    {
        public static const DEFAULT_NAME:String = "tso_star_favorites";

        private static const SHARED_FOLDER:String = "tso_star_favorites";
        private static const FILE_EXTENSION:String = ".json";
        private static const TEMP_SUFFIX:String = ".tmp";
        private static const LOCAL_PATH:String = "/";
        private static const FORMAT_VERSION:int = 1;
        private static const LOG_PREFIX:String = "[StarMenuFavorites] ";

        private var mName:String;
        private var mDirectory:File;
        private var mFile:File;
        private var mFileUnavailable:Boolean = false;
        private var mSharedObject:SharedObject;
        private var mSharedObjectUnavailable:Boolean = false;

        public function cStarMenuFavoritesStorage(name:String = DEFAULT_NAME, directory:File = null)
        {
            super();
            mName = name;
            mDirectory = directory;
        }

        internal function get storageFile():File
        {
            return resolveStorageFile();
        }

        public function read():Object
        {
            var file:File = resolveStorageFile();
            if (file != null)
            {
                if (file.exists)
                {
                    return readFromFile(file);
                }
                var migrated:Object = readFromSharedObject();
                if (migrated != null && writeToFile(file, migrated))
                {
                    clearSharedObject(LOCAL_PATH);
                    clearSharedObject(null);
                }
                return migrated;
            }
            return readFromSharedObject();
        }

        public function write(favorites:Object):Boolean
        {
            var file:File = resolveStorageFile();
            if (file != null)
            {
                return writeToFile(file, favorites);
            }
            return writeToSharedObject(favorites);
        }

        private function resolveStorageFile():File
        {
            if (mFile != null || mFileUnavailable)
            {
                return mFile;
            }
            try
            {
                var dir:File = mDirectory != null ? new File(mDirectory.nativePath) : resolveSharedDirectory();
                if (dir != null)
                {
                    mFile = dir.resolvePath(mName + FILE_EXTENSION);
                }
                else
                {
                    mFileUnavailable = true;
                }
            }
            catch (error:Error)
            {
                mFileUnavailable = true;
                cLog.warning(LOG_PREFIX + "file storage is not available: " + error.message);
            }
            return mFile;
        }

        private static function resolveSharedDirectory():File
        {
            if (File.applicationStorageDirectory != null)
            {
                // app-storage:/ has parent == null; resolve via the OS native path to reach %APPDATA%.
                var appStorage:File = new File(File.applicationStorageDirectory.nativePath);
                var appRoot:File = appStorage.parent;
                var sharedRoot:File = appRoot != null ? appRoot.parent : null;
                if (sharedRoot != null)
                {
                    return sharedRoot.resolvePath(SHARED_FOLDER);
                }
            }
            if (File.userDirectory != null)
            {
                return new File(File.userDirectory.nativePath).resolvePath(SHARED_FOLDER);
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
