package
{
    import GUI.GAME.StarMenuFavoritesTests;
    import flash.desktop.NativeApplication;
    import flash.display.Sprite;
    import flash.events.InvokeEvent;
    import flash.events.UncaughtErrorEvent;
    import flash.filesystem.File;
    import flash.filesystem.FileMode;
    import flash.filesystem.FileStream;

    /**
     * AIR entry point of the star menu favorites tests.
     * Arguments: [phase: main | restart] [report file]. The exit code is 0 when all tests have passed.
     */
    public class StarMenuFavoritesTestRunner extends Sprite
    {
        private var mReportPath:String = File.applicationStorageDirectory.resolvePath("test-results.txt").nativePath;

        public function StarMenuFavoritesTestRunner()
        {
            super();
            loaderInfo.uncaughtErrorEvents.addEventListener(UncaughtErrorEvent.UNCAUGHT_ERROR, onUncaughtError);
            NativeApplication.nativeApplication.addEventListener(InvokeEvent.INVOKE, onInvoke);
        }

        private function onInvoke(event:InvokeEvent):void
        {
            NativeApplication.nativeApplication.removeEventListener(InvokeEvent.INVOKE, onInvoke);
            var phase:String = event.arguments.length > 0 ? event.arguments[0] : StarMenuFavoritesTests.PHASE_MAIN;
            if (event.arguments.length > 1)
            {
                mReportPath = event.arguments[1];
            }
            var tests:StarMenuFavoritesTests = new StarMenuFavoritesTests();
            var failed:int = tests.run(phase);
            finish(tests.report, failed == 0 ? 0 : 1);
        }

        private function onUncaughtError(event:UncaughtErrorEvent):void
        {
            var error:Error = event.error as Error;
            finish("UNCAUGHT " + (error != null ? error.errorID + " " + error.message + "\r\n" + error.getStackTrace() : String(event.error)), 2);
        }

        private function finish(report:String, exitCode:int):void
        {
            try
            {
                var stream:FileStream = new FileStream();
                stream.open(new File(mReportPath), FileMode.WRITE);
                stream.writeUTFBytes(report + "\r\nexit code: " + exitCode + "\r\n");
                stream.close();
            }
            finally
            {
                NativeApplication.nativeApplication.exit(exitCode);
            }
        }
    }
}
