<#
.SYNOPSIS
    Compiles and runs the star menu favorites unit tests in the AIR runtime.

.DESCRIPTION
    The tests are a plain AS3 AIR application (no Flex) built from src\ of the client and the
    compiler settings of compiler-config.xml. AIR is taken from a captive-runtime application,
    for example the portable client folder with "Adobe AIR" and client.exe.
    Two processes are started: "main" runs the tests, "restart" checks the data stored by "main".
    The test application has its own id, so the storage of the real client is not touched.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tests\starmenu-favorites\run-tests.ps1 -AirRuntimeDir "D:\Games\tso_portable" -Java "C:\Java\bin\java.exe"
#>
param(
    [Parameter(Mandatory = $true)][string]$AirRuntimeDir,
    [string]$Java = "java",
    [string]$Launcher = "client.exe",
    [int]$TimeoutSeconds = 120,
    [switch]$KeepWorkDir
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$testSources = Join-Path $PSScriptRoot "src"
$appId = "tso.starmenu.favorites.tests"
$rotatedAppId = "tso.starmenu.favorites.tests.rotated"
$work = Join-Path ([IO.Path]::GetTempPath()) $appId
$appStorage = Join-Path $env:APPDATA $appId
$rotatedAppStorage = Join-Path $env:APPDATA $rotatedAppId

function Quote([string]$value) {
    if ($value -match '\s') { return '"' + $value + '"' }
    return $value
}

function Invoke-TestPhase([string]$phase) {
    $report = Join-Path $work "$phase.txt"
    $process = Start-Process -FilePath (Join-Path $work $Launcher) -ArgumentList @($phase, (Quote $report)) -PassThru
    $null = $process.Handle
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $process.Kill()
        throw "Phase '$phase' timed out"
    }
    if (-not (Test-Path $report)) {
        throw "Phase '$phase' wrote no report (exit code $($process.ExitCode))"
    }
    Get-Content $report -Encoding UTF8 | Write-Host
    return $process.ExitCode
}

foreach ($required in @("Adobe AIR", $Launcher)) {
    if (-not (Test-Path (Join-Path $AirRuntimeDir $required))) { throw "'$required' not found in $AirRuntimeDir" }
}
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $work "META-INF\AIR") | Out-Null

Write-Host "Compiling tests..."
$compilerArgs = @(
    "-Dfile.encoding=UTF-8", "-Duser.language=en", "-Duser.country=US", "-Xmx2g",
    "-Dflexlib=sdk\4.16.1\frameworks", "-jar", "sdk\4.16.1\lib\mxmlc.jar",
    "-load-config=compiler-config.xml", (Quote "-source-path+=$testSources"), "-compiler.debug=true",
    (Quote "-output=$work\favorites-tests.swf"), (Quote "$testSources\StarMenuFavoritesTestRunner.as")
)
$compiler = Start-Process -FilePath $Java -ArgumentList $compilerArgs -WorkingDirectory $root -NoNewWindow -Wait -PassThru `
    -RedirectStandardOutput (Join-Path $work "compile.log") -RedirectStandardError (Join-Path $work "compile-errors.log")
if ($compiler.ExitCode -ne 0) {
    Get-Content (Join-Path $work "compile.log"), (Join-Path $work "compile-errors.log") | Select-Object -Last 40 | Write-Host
    throw "Compilation failed"
}

Copy-Item (Join-Path $AirRuntimeDir "Adobe AIR") (Join-Path $work "Adobe AIR") -Recurse
Copy-Item (Join-Path $AirRuntimeDir $Launcher) $work
foreach ($optional in @("mimetype", "META-INF\AIR\hash")) {
    $source = Join-Path $AirRuntimeDir $optional
    if (Test-Path $source) { Copy-Item $source (Join-Path $work $optional) }
}
$filename = [IO.Path]::GetFileNameWithoutExtension($Launcher)
@"
<?xml version="1.0" encoding="utf-8"?>
<application xmlns="http://ns.adobe.com/air/application/15.0">
    <id>$appId</id>
    <filename>$filename</filename>
    <name>TSO star menu favorites tests</name>
    <versionNumber>1.0.0</versionNumber>
    <initialWindow>
        <content>favorites-tests.swf</content>
        <visible>false</visible>
    </initialWindow>
</application>
"@ | Set-Content (Join-Path $work "META-INF\AIR\application.xml") -Encoding UTF8

$exitCodes = @()
try {
    if (Test-Path $appStorage) { Remove-Item $appStorage -Recurse -Force }
    if (Test-Path $rotatedAppStorage) { Remove-Item $rotatedAppStorage -Recurse -Force }
    $exitCodes += Invoke-TestPhase "main"
    $exitCodes += Invoke-TestPhase "restart"

    $appXmlPath = Join-Path $work "META-INF\AIR\application.xml"
    (Get-Content $appXmlPath -Raw) -replace "<id>$([regex]::Escape($appId))</id>", "<id>$rotatedAppId</id>" | Set-Content $appXmlPath -Encoding UTF8
    if (Test-Path $appStorage) { Remove-Item $appStorage -Recurse -Force }
    $exitCodes += Invoke-TestPhase "appid-change"
}
finally {
    if (Test-Path $appStorage) { Remove-Item $appStorage -Recurse -Force }
    if (Test-Path $rotatedAppStorage) { Remove-Item $rotatedAppStorage -Recurse -Force }
    if (-not $KeepWorkDir) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}

if (($exitCodes | Where-Object { $_ -ne 0 }).Count -gt 0) {
    Write-Host "TESTS FAILED (exit codes: $($exitCodes -join ', '))"
    exit 1
}
Write-Host "ALL TESTS PASSED"
