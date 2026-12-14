param([string]$ProjectId, [string]$TargetPlatform, [string]$BuildMode)

$ErrorActionPreference = 'Stop'
$backend = Join-Path $env:FLUTTER_ROOT 'packages\flutter_tools\bin\tool_backend.bat'
# Keep CMake and the output in the original checkout. Only the Flutter AOT
# subprocess needs an ASCII working directory for its absolute file arguments.
$aliasPath = Join-Path ([IO.Path]::GetTempPath()) "CreatorDistill-$ProjectId"
$junction = New-Item -ItemType Junction -Path $aliasPath -Target $env:PROJECT_DIR
try {
    $env:PROJECT_DIR = $junction.FullName
    & $backend $TargetPlatform $BuildMode
    $result = $LASTEXITCODE
} finally {
    $junction.Delete()
}
exit $result
