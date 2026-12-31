# Builds Screen Refilm from this folder, installs it, and removes everything the build needed.
#   powershell -ExecutionPolicy Bypass -File setup.ps1          install or update
#   powershell -ExecutionPolicy Bypass -File setup.ps1 -Keep    the same, but keep the build files
#
# Installs the plugin for DaVinci Resolve and other OpenFX editors, and the screen-refilm command.
# The plugin folder belongs to the system, so you are asked for your password once, at the end.
# The build uses .setup/, which is deleted only after the tests have passed and the copies are in
# place. If anything fails it stays, so a second try is quick.
param([switch]$Keep)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # the progress bar makes downloads many times slower

function Die($why) { Write-Host "`nNot installed: $why" -ForegroundColor Red; exit 1 }
function Step($what) { Write-Host "`n== $what" }
trap { Die $_ }

if ($env:OS -ne 'Windows_NT') { Die 'this script is for Windows. On Mac and Linux use: sh setup.sh' }
Set-Location -LiteralPath $PSScriptRoot
if (-not (Test-Path 'screen-refilm\CMakeLists.txt')) { Die 'run this from the Screen Refilm source folder' }
$work = Join-Path $PSScriptRoot '.setup' # everything this script downloads
New-Item -ItemType Directory -Force $work | Out-Null
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# --- C++ compiler -------------------------------------------------------------------------
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$part = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'ARM64' } else { 'x86.x64' }
$vs = if (Test-Path $vswhere) { & $vswhere -latest -products * -requires "Microsoft.VisualStudio.Component.VC.Tools.$part" -property installationPath }
if (-not $vs) {
  Die ("Microsoft's C++ build tools are missing. Install them, then run this again:`n" +
    '  winget install Microsoft.VisualStudio.2022.BuildTools --override "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"')
}
$cmake = Get-Command cmake -ErrorAction SilentlyContinue
$cmake = if ($cmake) { $cmake.Source } else { Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe' } # comes with the build tools
if (-not (Test-Path -LiteralPath $cmake)) { Die 'CMake is missing. Install it with: winget install Kitware.CMake' }
$ctest = Join-Path (Split-Path $cmake) 'ctest.exe'

# --- Build and test -----------------------------------------------------------------------
$build = Join-Path $work 'build'
$dir = Join-Path $env:LOCALAPPDATA 'Programs\Screen Refilm'
Step 'Building'
& $cmake -S screen-refilm -B $build -DCMAKE_BUILD_TYPE=Release
if ($LASTEXITCODE) { Die 'the build could not be prepared' }
& $cmake --build $build --config Release --parallel
if ($LASTEXITCODE) { Die 'the build failed' }
Step 'Testing'
$built = @(Get-ChildItem -LiteralPath $build -Recurse -File -Filter screen-refilm.exe)[0].FullName
$bundle = Join-Path $build 'ScreenRefilm.ofx.bundle'
& $built --list | Out-Null
if ($LASTEXITCODE) { Die 'the new program does not start. An older version, if any, is unchanged' }
$ofx = Join-Path $bundle 'Contents\Win64\ScreenRefilm.ofx'
if (-not (Test-Path -LiteralPath $ofx)) { Die 'the plugin was not built' }

# --- Install and clean up -----------------------------------------------------------------
Step 'Installing (Windows asks for permission, because plugins go into a system folder)'
New-Item -ItemType Directory -Force $dir | Out-Null
$exe = Join-Path $dir 'screen-refilm.exe'
try { Copy-Item -LiteralPath $built $exe -Force }
catch { Die "$exe could not be replaced. If it is running, wait for it to finish, then run this again" }
$plugins = Join-Path $env:CommonProgramFiles 'OFX\Plugins'
$copy = "New-Item -ItemType Directory -Force '$plugins' | Out-Null; Copy-Item -LiteralPath '$($bundle.Replace("'", "''"))' '$plugins' -Recurse -Force"
$code = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($copy))
Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList "-NoProfile -EncodedCommand $code"
$there = Join-Path $plugins 'ScreenRefilm.ofx.bundle\Contents\Win64\ScreenRefilm.ofx'
if (-not (Test-Path -LiteralPath $there) -or (Get-FileHash -LiteralPath $there).Hash -ne (Get-FileHash -LiteralPath $ofx).Hash) {
  Die 'the plugin could not be copied. If your editor is open, close it and run this again (it will be quick)'
}

# Adds the folder to your PATH, once, without expanding what is already there
$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
$path = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
if (($path -split ';') -notcontains $dir) {
  $key.SetValue('Path', ($path.TrimEnd(';') + ";$dir").TrimStart(';'), 'ExpandString')
  [Environment]::SetEnvironmentVariable('KYAN0S_SETUP', $null, 'User') # tells open programs that PATH changed
}
$key.Close()

if ($Keep) {
  Step 'Keeping the build files'
} else {
  Step 'Removing the build files and downloads'
  $old = @($work) | Where-Object { Test-Path -LiteralPath $_ }
  $size = (Get-ChildItem -LiteralPath $old -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
  try {
    foreach ($o in $old) { Remove-Item -LiteralPath $o -Recurse -Force }
    Write-Host ('Freed {0:N0} MB' -f ($size / 1MB))
  } catch { Write-Host "Some build files are still in use. You can delete these yourself: $($old -join ', ')" }
}
if (Test-Path -LiteralPath .git -PathType Container) { git rev-parse HEAD | Set-Content -LiteralPath .git\setup-installed -Encoding Ascii }

Write-Host "`nScreen Refilm is installed. Restart your editor. In DaVinci Resolve it is under"
Write-Host 'Effects > OpenFX > Editing Plugins. In a new terminal the command is screen-refilm.'
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) { Write-Host 'The command also needs ffmpeg: winget install Gyan.FFmpeg. The plugin does not.' }
exit 0
