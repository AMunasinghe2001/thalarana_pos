$ErrorActionPreference = 'Stop'
$packageApp = Join-Path $PSScriptRoot 'app'
$installRoot = Join-Path $env:LOCALAPPDATA 'Programs\ThalAranaPOS'
$appExe = Join-Path $installRoot 'thalarana_pos.exe'

if (-not (Test-Path -LiteralPath (Join-Path $packageApp 'thalarana_pos.exe'))) {
    throw 'The Thal Arana POS app files are missing. Extract the full ZIP before installing.'
}

New-Item -ItemType Directory -Path $installRoot -Force | Out-Null
Copy-Item -Path (Join-Path $packageApp '*') -Destination $installRoot -Recurse -Force

$menuRoot = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Thal Arana POS'
New-Item -ItemType Directory -Path $menuRoot -Force | Out-Null
$shortcutShell = New-Object -ComObject WScript.Shell
foreach ($shortcutPath in @(
    (Join-Path $menuRoot 'Thal Arana POS.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Thal Arana POS.lnk')
)) {
    $shortcut = $shortcutShell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $appExe
    $shortcut.WorkingDirectory = $installRoot
    $shortcut.IconLocation = "$appExe,0"
    $shortcut.Save()
}

Start-Process -FilePath $appExe -WorkingDirectory $installRoot
