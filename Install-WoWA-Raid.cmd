@echo off
rem WoWA Raid installer / updater for World of Warcraft: Forever. Double-click it. Run it again later to update.
rem It downloads the newest release from GitHub and puts the two addon folders into Interface\AddOns.
rem Everything below the ::PSSTART line is plain PowerShell: open this file in Notepad to read exactly what it does.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t = [IO.File]::ReadAllText('%~f0'); $i = $t.LastIndexOf('::PS' + 'START'); & ([scriptblock]::Create($t.Substring($i + 9)))"
set rc=%errorlevel%
if not defined WOWA_NO_PAUSE pause
exit /b %rc%
::PSSTART
$ErrorActionPreference = 'Stop'
$Repo = 'osbelmorell/wowa-raid'                       # GitHub owner/name, filled in by tools\raid-share.ps1 -Publish
$Folders = 'WoWARaid', 'WoWARaid_Core'
$Home2 = Join-Path $env:LOCALAPPDATA 'WoWA-Raid'   # remembers your WoW folder, keeps backups
New-Item -ItemType Directory -Force $Home2 | Out-Null
$pathFile = Join-Path $Home2 'wow-path.txt'

function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Test-WoW($p) { if (-not $p) { return $false }; (Test-Path (Join-Path $p 'Wow.exe')) -or (Test-Path (Join-Path $p 'Interface')) }

try {
  Say 'WoWA Raid installer' 'Cyan'

  # 1. Find the WoW: Forever folder (the one with Wow.exe and Interface, usually ...\World of Warcraft\_forever_)
  $wow = $env:WOWA_TEST_WOW
  if (-not $wow -and (Test-Path $pathFile)) { $wow = (Get-Content $pathFile -Raw).Trim() }
  if (-not (Test-WoW $wow)) {
    $wow = $null
    foreach ($base in ${env:ProgramFiles(x86)}, $env:ProgramFiles, 'C:\Games', 'D:\Games', 'D:\') {
      if (-not $base) { continue }
      $c = Join-Path $base 'World of Warcraft\_forever_'
      if (Test-WoW $c) { $wow = $c; break }
    }
  }
  while (-not (Test-WoW $wow)) {
    Say 'Could not find WoW: Forever. Paste the folder that has Wow.exe in it (e.g. C:\Program Files (x86)\World of Warcraft\_forever_):' 'Yellow'
    $wow = (Read-Host 'WoW folder').Trim('"', ' ')
  }
  Set-Content -Path $pathFile -Value $wow -Encoding UTF8
  $addons = Join-Path $wow 'Interface\AddOns'
  New-Item -ItemType Directory -Force $addons | Out-Null
  Say "WoW folder: $wow"

  # 2. Get the newest release (or a local zip when testing)
  $zip = $env:WOWA_TEST_ZIP
  if (-not $zip) {
    if ($Repo -like '*__*') { throw 'This installer has no GitHub address in it. Download it from the WoWA Raid release page.' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers @{ 'User-Agent' = 'WoWA-Raid-Installer' }
    $asset = $rel.assets | Where-Object { $_.name -like 'WoWARaid-*.zip' } | Select-Object -First 1
    if (-not $asset) { throw "The newest release ($($rel.tag_name)) has no WoWARaid zip." }
    $zip = Join-Path $env:TEMP $asset.name
    Say "Downloading $($asset.name) ..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing -Headers @{ 'User-Agent' = 'WoWA-Raid-Installer' }
  }

  # 3. Unpack to a temp folder and check it is really WoWA Raid
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $tmp = Join-Path $env:TEMP ('WoWARaid-' + [guid]::NewGuid().ToString('N'))
  [IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
  foreach ($f in $Folders) {
    if (-not (Test-Path (Join-Path $tmp "$f\$f.toc"))) { throw "The download is not WoWA Raid (no $f\$f.toc inside)." }
  }
  $newVer = ((Get-Content (Join-Path $tmp 'WoWARaid\WoWARaid.toc')) -match '^##\s*Version:' | Select-Object -First 1) -replace '^##\s*Version:\s*', ''
  $oldToc = Join-Path $addons 'WoWARaid\WoWARaid.toc'
  $oldVer = if (Test-Path $oldToc) { ((Get-Content $oldToc) -match '^##\s*Version:' | Select-Object -First 1) -replace '^##\s*Version:\s*', '' } else { '' }
  if ($oldVer -and $oldVer.Trim() -eq $newVer.Trim()) {
    Say "WoWA Raid $newVer is already installed. Nothing to do." 'Green'
    Remove-Item $tmp -Recurse -Force
    return
  }

  # 4. Replace the folders (old ones go to a backup); never touch a developer link
  foreach ($f in $Folders) {
    $dest = Join-Path $addons $f
    if (Test-Path $dest) {
      if ((Get-Item $dest -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "$dest is a link to a developer copy. Not touching it (the developer updates it with git)."
      }
    }
  }
  $bak = Join-Path $Home2 ('backup\' + $(if ($oldVer) { $oldVer.Trim() } else { 'none' }) + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
  foreach ($f in $Folders) {
    $dest = Join-Path $addons $f
    if (Test-Path $dest) {
      New-Item -ItemType Directory -Force $bak | Out-Null
      Move-Item $dest (Join-Path $bak $f)
    }
    Copy-Item (Join-Path $tmp $f) $dest -Recurse
  }
  Remove-Item $tmp -Recurse -Force
  Say ''
  if ($oldVer) { Say "Updated WoWA Raid $oldVer -> $newVer." 'Green' } else { Say "Installed WoWA Raid $newVer." 'Green' }
  if ($oldVer) { Say "Old version kept in $bak" }
  if (Get-Process -Name Wow -ErrorAction SilentlyContinue) {
    Say 'WoW is running: quit the game and start it again (a /reload does not see new files).' 'Yellow'
  } else {
    Say 'Start WoW, check WoWA Raid and WoWA Raid - Core are on in AddOns, log in and type /wraid.'
  }
} catch [UnauthorizedAccessException] {
  Say "Windows did not allow writing to the WoW folder. Right-click Install-WoWA-Raid.cmd > Run as administrator. ($($_.Exception.Message))" 'Red'
  exit 1
} catch {
  $m = $_.Exception.Message
  if ($m -match 'denied') { $m += ' (try: right-click Install-WoWA-Raid.cmd > Run as administrator)' }
  Say ("Install failed: " + $m) 'Red'
  exit 1
}
