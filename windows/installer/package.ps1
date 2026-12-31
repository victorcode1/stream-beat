# Arma el instalador de una edicion a partir de app/build y lo deja en out/.
param([Parameter(Mandatory)][ValidateSet('main', 'radio')][string]$Edition)
$ErrorActionPreference = 'Stop'

$editions = @{
    main  = @{ Name = 'StreamBeat Music'; Id = '{{E6A1C0F3-7C0B-4B0E-9B0D-5B2C8C1F2A11}' }
    radio = @{ Name = 'StreamBeat Radio'; Id = '{{3D5E9B52-1A74-4E3C-8F5A-0C9D7E4B6F22}' }
}
$name = $editions[$Edition].Name
$source = Resolve-Path 'app/build/windows/x64/runner/Release'

$pubspec = Get-Content 'app/pubspec.yaml' -Raw
if ($pubspec -notmatch '(?m)^version: (\d+\.\d+\.\d+)\+(\d+)') { throw 'pubspec sin version.' }
$version, $build = $Matches[1], $Matches[2]

$product = (Get-Item "$source/flow_music.exe").VersionInfo.ProductName
if ($product -ne $name) { throw "El ejecutable dice '$product' y debia decir '$name'." }

# Bibliotecas de Visual C++: sin ellas la app no abre en un Windows limpio.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$studio = & $vswhere -latest -products * -property installationPath
$runtime = Get-ChildItem "$studio\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
    Sort-Object FullName | Select-Object -Last 1
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
    Copy-Item (Join-Path $runtime.FullName $dll) $source
}

$out = (New-Item -ItemType Directory -Force 'out').FullName
$file = "$($name -replace ' ', '-')-$version-$build-Windows"
$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
& $iscc "/DAppId=$($editions[$Edition].Id)" "/DAppName=$name" "/DAppVersion=$version" `
    "/DFileVersion=$version.$build" "/DSourceDir=$source" "/DOutputDir=$out" "/DOutputName=$file" `
    "/DIconFile=$(Resolve-Path 'app/windows/runner/resources/app_icon.ico')" `
    "$PSScriptRoot/streambeat.iss"
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup fallo.' }

git -C app rev-parse HEAD | Set-Content "$out/commit.txt"
Get-FileHash "$out/$file.exe" -Algorithm SHA256 | Format-List
