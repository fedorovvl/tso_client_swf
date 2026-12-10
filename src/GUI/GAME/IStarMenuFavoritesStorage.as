package GUI.GAME
{
    /**
     * Persistence of the star menu favorites. Implementations must not throw:
     * a storage problem must never break the star menu.
     */
    public interface IStarMenuFavoritesStorage
    {
        /**
         * Returns the stored favorites or null if nothing is stored or the storage is not available.
         */
        function read():Object;

        /**
         * Stores the favorites. Returns false if they could not be written.
         */
        function write(favorites:Object):Boolean;
    }
}
