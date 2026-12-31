# Instala el .exe recien creado, abre la app, guarda una captura y desinstala.
param([Parameter(Mandatory)][ValidateSet('main', 'radio')][string]$Edition)
$ErrorActionPreference = 'Stop'

$name = @{ main = 'StreamBeat Music'; radio = 'StreamBeat Radio' }[$Edition]
$setup = Get-ChildItem 'out/*-Windows.exe' | Select-Object -First 1
$folder = "$env:LOCALAPPDATA\Programs\$name"
$data = "$env:APPDATA\Victor Flores\$name"

$install = Start-Process $setup.FullName '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait -PassThru
if ($install.ExitCode -ne 0) { throw "El instalador fallo ($($install.ExitCode))." }

$app = Start-Process "$folder\flow_music.exe" -PassThru
Start-Sleep -Seconds 30

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$image = New-Object System.Drawing.Bitmap $screen.Width, $screen.Height
[System.Drawing.Graphics]::FromImage($image).CopyFromScreen($screen.Location, [System.Drawing.Point]::Empty, $screen.Size)
$image.Save("$PWD\out\captura.png")

if ($app.HasExited) { throw "La app se cerro sola ($($app.ExitCode))." }
if (-not (Get-ChildItem "$data\*.hive" -ErrorAction SilentlyContinue)) { throw "No guardo sus datos en $data." }

$second = Start-Process "$folder\flow_music.exe" -PassThru
if (-not $second.WaitForExit(10000)) { throw 'Se abrieron dos copias a la vez.' }

Copy-Item "$data\playback_log.txt" out -ErrorAction SilentlyContinue
Stop-Process $app -Force
$app.WaitForExit()

Start-Process "$folder\unins000.exe" '/VERYSILENT', '/SUPPRESSMSGBOXES' -Wait
if (Test-Path "$folder\flow_music.exe") { throw 'La desinstalacion dejo la app.' }
if (-not (Test-Path $data)) { throw 'La desinstalacion borro los datos del usuario.' }
"$name se instala, abre, guarda datos y se desinstala."
