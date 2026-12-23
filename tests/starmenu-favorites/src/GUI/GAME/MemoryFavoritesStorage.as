package GUI.GAME
{
    import flash.utils.ByteArray;

    /**
     * In-memory storage. Copies the data through AMF, like a SharedObject does.
     */
    internal class MemoryFavoritesStorage implements IStarMenuFavoritesStorage
    {
        private var mData:*;
        private var mWriteCount:int = 0;

        public function MemoryFavoritesStorage(initialData:* = null)
        {
            super();
            mData = copy(initialData);
        }

        public function read():Object
        {
            return copy(mData);
        }

        public function write(favorites:Object):Boolean
        {
            mData = copy(favorites);
            mWriteCount++;
            return true;
        }

        public function get data():*
        {
            return mData;
        }

        public function get writeCount():int
        {
            return mWriteCount;
        }

        private static function copy(value:*):*
        {
            if (value == null)
            {
                return value;
            }
            var bytes:ByteArray = new ByteArray();
            bytes.writeObject(value);
            bytes.position = 0;
            return bytes.readObject();
        }
    }
}
