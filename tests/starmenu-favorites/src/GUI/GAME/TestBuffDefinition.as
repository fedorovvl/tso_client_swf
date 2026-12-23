package GUI.GAME
{
    import BuffSystem.cBuffDefinition;

    internal class TestBuffDefinition extends cBuffDefinition
    {
        private var mTestResourceName:String;

        public function TestBuffDefinition(buffType:String, resourceName:String)
        {
            super(1, buffType);
            mTestResourceName = resourceName;
        }

        override public function GetResourceName_string():String
        {
            return mTestResourceName;
        }
    }
}
