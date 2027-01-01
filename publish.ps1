# Releases a new version:  .\publish.ps1 1.0.1 "What changed"
# Installed apps then show the update pop-up.
param([Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version, [string]$Notes = '')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$releases = Join-Path $PSScriptRoot 'release'
New-Item -ItemType Directory -Force $releases | Out-Null

function Edit-Text($path, $pattern, $value) {
    $text = [IO.File]::ReadAllText("$PSScriptRoot\$path") -replace $pattern, $value
    [IO.File]::WriteAllText("$PSScriptRoot\$path", $text)
}
$build = 1 + [int]([regex]::Match((Get-Content pubspec.yaml -Raw), '(?m)^version: [\d.]+\+(\d+)').Groups[1].Value)
Edit-Text 'pubspec.yaml' '(?m)^version: .*?(?=\r?$)' "version: $Version+$build"
Edit-Text 'lib\update.dart' "const appVersion = '[^']*';" "const appVersion = '$Version';"

$env:JAVA_TOOL_OPTIONS = '-Djavax.net.ssl.trustStoreType=Windows-ROOT'
$flutter = 'D:\dtek\tools\flutter\bin\flutter.bat'
& $flutter test
if ($LASTEXITCODE) { throw 'Tests failed. Nothing was published.' }
if (-not (Test-Path secrets.json)) { throw 'secrets.json (sheet link and access code) is missing. Nothing was published.' }
& $flutter build apk --release --target-platform android-arm,android-arm64 --dart-define-from-file=secrets.json
if ($LASTEXITCODE) { throw 'Build failed. Nothing was published.' }

Copy-Item build\app\outputs\flutter-apk\app-release.apk "$releases\caretick.apk" -Force
$info = [ordered]@{
    version = $Version
    url     = 'https://raw.githubusercontent.com/MADHAVAN-ZIPNOW/CareTick/main/release/caretick.apk'
    sha256  = (Get-FileHash "$releases\caretick.apk" -Algorithm SHA256).Hash.ToLower()
    notes   = $Notes
} | ConvertTo-Json
[IO.File]::WriteAllText((Join-Path (Resolve-Path $releases) 'version.json'), $info)
git add -A
git commit -m "CareTick $Version"
git push origin HEAD:main
if ($LASTEXITCODE) { throw 'Upload failed. Run: git push origin HEAD:main' }
Write-Host "Published CareTick $Version"
