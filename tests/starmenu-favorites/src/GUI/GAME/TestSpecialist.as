package GUI.GAME
{
    import Communication.VO.dUniqueID;
    import Specialists.cSpecialist;

    internal class TestSpecialist extends cSpecialist
    {
        private var mTestUniqueId:dUniqueID;

        public function TestSpecialist(uniqueId:dUniqueID)
        {
            super(false);
            mTestUniqueId = uniqueId;
        }

        override public function GetUniqueID():dUniqueID
        {
            return mTestUniqueId;
        }
    }
}
