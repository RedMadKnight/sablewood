# Installs and updates the project on Windows. Run it once to install; run it again any time to
# update: it does only the steps that are not done yet.
#
#   1. fetches the newest version from the repository (when this is a git checkout with no local changes)
#   2. finds the installed game (the last setup's folder, Battle.net's entry in Windows, Steam's libraries,
#      the usual folders) and offers it: Enter takes it, or give another folder; it is remembered
#   3. downloads Godot and checks its SHA-512
#   4. fetches godot-cpp at the commit the repository pins
#   5. downloads the type definitions (d4data's definitions.json, MIT) and checks their SHA-256
#   6. finds or offers to install the C++ tools and CMake, and builds the native module when it is
#      missing or older than its sources
#   7. imports the project, writes start.cmd and puts a shortcut on the desktop
#
# Run it with setup.cmd (double-click), or: powershell -ExecutionPolicy Bypass -File setup.ps1
#
#   -GameDir <folder>   the game folder with .build.info and Data\ (else the one found is offered)
#   -Defs <file>        your own definitions.json (else the pinned one is downloaded to tools\d4data)
#   -NoUpdate           do not fetch from the repository
#   -Yes                take the game folder that was found without asking
#   -NoShortcut         no shortcut on the desktop
#   -NoLaunch           do not start the game at the end
#   -Rebuild            build the native module again even when it is up to date
param(
    [string]$GameDir = "",
    [string]$Defs = "",
    [switch]$Yes,
    [switch]$NoShortcut,
    [switch]$NoUpdate,
    [switch]$NoLaunch,
    [switch]$Rebuild,
    [switch]$Restarted   # set by the script itself when it starts again after updating itself
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # Invoke-WebRequest is slow with its progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$GodotVersion = "4.7.2"
$GodotCppCommit = "e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77"   # native/godot-cpp, as the repository pins it
$DefsCommit = "a611a3a48853828953fdacddde6e909cc7cf521c"       # DiabloTools/d4data, as docs/SOURCES.md names it
$DefsSha256 = "92A5B699E2A70EEB4FC0F9F5B010BE8E8DB1C8D6C4F5836B7959E82E5FCD2BF4"
$Root = $PSScriptRoot
$Tools = Join-Path $Root "tools"
$GodotDir = Join-Path $Tools "godot"
$GodotExe = Join-Path $GodotDir "Godot_v$GodotVersion-stable_win64.exe"
$GodotConsole = Join-Path $GodotDir "Godot_v$GodotVersion-stable_win64_console.exe"
$Library = Join-Path $Root "bin\libswnative.windows.template_release.x86_64.dll"
$Settings = Join-Path $Tools "setup.json"   # what setup remembers: the game folder, your own definitions

function Step($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Fail($text) { Write-Host $text -ForegroundColor Red; exit 1 }
function Ask($question) {
    $answer = Read-Host "$question [Y/n]"
    return ($answer -eq "" -or $answer -match "^[Yy]")
}
# [IO.Path] and [IO.File] rather than Join-Path and Test-Path: those fail on a drive that is not there and read
# [ and ] in a name as a pattern
# What a folder lacks to be the game's, "" when it has all that is read from it.
function Get-Missing($dir) {
    if ([string]::IsNullOrWhiteSpace($dir)) { return "no folder given" }
    try {
        if (-not [IO.Directory]::Exists($dir)) { return "there is no such folder" }
        $info = [IO.Path]::Combine($dir, ".build.info")
        $data = [IO.Path]::Combine($dir, "Data\data")
        if (-not [IO.File]::Exists($info)) { return "no .build.info in it" }
        if (-not [IO.Directory]::Exists($data)) { return "no Data\data in it" }
        if ([IO.Directory]::GetFiles($data, "*.idx").Count -eq 0) { return "no index files (*.idx) in Data\data" }
        if ([IO.Directory]::GetFiles($data, "data.*").Count -eq 0) { return "no archives (data.000, ...) in Data\data" }
        if (-not [IO.File]::Exists([IO.Path]::Combine($dir, "Diablo IV.exe")) -and [IO.File]::ReadAllText($info) -notmatch "fenris") { return "it belongs to another game" }
        return ""
    } catch { return $_.Exception.Message }
}
function Is-GameDir($dir) { return (Get-Missing $dir) -eq "" }

# Where the game is installed: the folders worth looking at, the likeliest first.
function Get-GameCandidates {
    # Battle.net's own entry under "Installed apps"
    foreach ($key in "HKLM:\SOFTWARE\WOW6432Node", "HKLM:\SOFTWARE", "HKCU:\SOFTWARE") {
        Get-ItemProperty "$key\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue |
            Where-Object { $_.PSObject.Properties["DisplayName"] -and $_.DisplayName -like "Diablo IV*" -and $_.PSObject.Properties["InstallLocation"] } |
            ForEach-Object { $_.InstallLocation }
    }
    # Steam: its library folders may lie on any drive
    $steam = (Get-ItemProperty "HKCU:\SOFTWARE\Valve\Steam" -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $libraries = @($steam)
        $list = [IO.Path]::Combine($steam, "steamapps\libraryfolders.vdf")
        if ([IO.File]::Exists($list)) {
            $libraries += [regex]::Matches([IO.File]::ReadAllText($list), '"path"\s+"([^"]+)"') | ForEach-Object { $_.Groups[1].Value -replace "\\\\", "\" }
        }
        foreach ($library in $libraries) { [IO.Path]::Combine($library, "steamapps\common\Diablo IV") }
    }
    # the usual places on every fixed drive
    foreach ($drive in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq "Fixed" -and $_.IsReady }) {
        foreach ($place in "Program Files (x86)", "Program Files", "", "Games", "Gry", "Battle.net", "Blizzard") {
            [IO.Path]::Combine($drive.Name, $place, "Diablo IV")
        }
    }
}

# --- 1. the newest version ---
Step "Updating"
$isCheckout = (Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path (Join-Path $Root ".git"))
if ($NoUpdate -or $Restarted) {
    Write-Host "Skipped"
} elseif (-not $isCheckout) {
    Write-Host "Not a git checkout: nothing to fetch (download a newer copy to update)."
} else {
    $dirty = git -C $Root status --porcelain --untracked-files=no
    if ($dirty) {
        Write-Host "Local changes in the working tree: not updating (they are kept as they are)." -ForegroundColor Yellow
    } else {
        $before = git -C $Root rev-parse HEAD
        git -C $Root pull --ff-only --quiet
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Could not update (offline, or the branch has diverged): setting up what is here." -ForegroundColor Yellow
        } else {
            $after = git -C $Root rev-parse HEAD
            if ($before -eq $after) {
                Write-Host "Already the newest version"
            } else {
                Write-Host "Updated $($before.Substring(0, 7)) -> $($after.Substring(0, 7))"
                # a newer setup script takes over, once
                $changed = git -C $Root diff --name-only $before $after -- setup.ps1
                if ($changed) {
                    Write-Host "setup.ps1 itself changed: starting the new one"
                    $again = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $Root "setup.ps1"), "-Restarted")
                    if ($GameDir -ne "") { $again += @("-GameDir", $GameDir) }
                    if ($Defs -ne "") { $again += @("-Defs", $Defs) }
                    if ($Yes) { $again += "-Yes" }
                    if ($NoShortcut) { $again += "-NoShortcut" }
                    if ($NoLaunch) { $again += "-NoLaunch" }
                    if ($Rebuild) { $again += "-Rebuild" }
                    & powershell @again
                    exit $LASTEXITCODE
                }
            }
        }
    }
    Write-Host ("Version: " + (git -C $Root log --oneline -1))
}

# --- 2. the game folder ---
Step "The game folder"
New-Item -ItemType Directory -Force $Tools | Out-Null
$saved = @{}
if (Test-Path $Settings) {
    try { (Get-Content $Settings -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $saved[$_.Name] = [string]$_.Value } } catch { $saved = @{} }
}
$given = $GameDir.Trim().Trim('"')
if ($given -ne "" -and -not (Is-GameDir $given)) {
    Write-Host "Not a folder of the game: $given ($(Get-Missing $given))" -ForegroundColor Yellow
    $given = ""
}
if ($given -ne "") {
    $GameDir = $given
} else {
    $found = ""
    if ($saved.ContainsKey("game_dir") -and (Is-GameDir $saved["game_dir"])) {
        $found = $saved["game_dir"]
        Write-Host "From the last setup: $found"
    } else {
        $found = [string](Get-GameCandidates | Where-Object { Is-GameDir $_ } | Select-Object -First 1)
        if ($found -ne "") { Write-Host "Found: $found" } else { Write-Host "The installed game was not found by itself." -ForegroundColor Yellow }
    }
    if ($Yes -and $found -ne "") {
        $GameDir = $found
    } else {
        while ($true) {
            if ($found -ne "") { $question = "Press Enter to use it, or type another game folder" } else { $question = "Game folder (the one with .build.info and Data\)" }
            $GameDir = ([string](Read-Host $question)).Trim().Trim('"')
            if ($GameDir -eq "" -and $found -ne "") { $GameDir = $found }
            if (Is-GameDir $GameDir) { break }
            if ($GameDir -ne "") { Write-Host "Not a folder of the game: $GameDir ($(Get-Missing $GameDir))" -ForegroundColor Yellow }
        }
    }
}
$GameDir = (Resolve-Path -LiteralPath $GameDir).Path
Write-Host "Game files: $GameDir"

# --- 3. Godot ---
Step "Godot $GodotVersion"
if (Test-Path $GodotExe) {
    Write-Host "Already in tools\godot"
} else {
    New-Item -ItemType Directory -Force $GodotDir | Out-Null
    $zipName = "Godot_v$GodotVersion-stable_win64.exe.zip"
    $base = "https://github.com/godotengine/godot/releases/download/$GodotVersion-stable"
    $zip = Join-Path $GodotDir $zipName
    $sums = Join-Path $GodotDir "SHA512-SUMS.txt"
    Write-Host "Downloading $base/$zipName"
    Invoke-WebRequest "$base/$zipName" -OutFile $zip -UseBasicParsing
    Invoke-WebRequest "$base/SHA512-SUMS.txt" -OutFile $sums -UseBasicParsing
    $line = Get-Content $sums | Where-Object { $_ -match [regex]::Escape($zipName) + "$" } | Select-Object -First 1
    if ($null -eq $line) { Fail "SHA512-SUMS.txt has no line for $zipName" }
    $want = ($line -split "\s+")[0].ToUpper()
    $got = (Get-FileHash $zip -Algorithm SHA512).Hash.ToUpper()
    if ($want -ne $got) { Remove-Item $zip; Fail "The Godot download does not match its SHA-512: removed" }
    Write-Host "SHA-512 checked"
    Expand-Archive $zip $GodotDir -Force
    Remove-Item $zip, $sums
    # an older Godot from an earlier setup is not needed any more
    Get-ChildItem $GodotDir -Filter "Godot_v*" | Where-Object { $_.Name -notmatch [regex]::Escape("v$GodotVersion-") } | Remove-Item -Force
}
if (-not (Test-Path $GodotConsole)) { Fail "No $GodotConsole after unpacking" }

# --- 4. godot-cpp (the native module's Godot bindings) ---
Step "godot-cpp"
$cppDir = Join-Path $Root "native\godot-cpp"
$cppMark = Join-Path $cppDir ".setup-commit"   # written when the sources came as a download, not a submodule
if ($isCheckout) {
    git -C $Root submodule update --init native/godot-cpp
    if ($LASTEXITCODE -ne 0) { Fail "git submodule update failed" }
    Write-Host "At the commit the repository pins"
} elseif ((Test-Path (Join-Path $cppDir "CMakeLists.txt")) -and (Test-Path $cppMark) -and ((Get-Content $cppMark -Raw).Trim() -eq $GodotCppCommit)) {
    Write-Host "Already in native\godot-cpp"
} else {
    $zip = Join-Path $Root "native\godot-cpp.zip"
    Write-Host "Downloading godot-cpp $GodotCppCommit"
    Invoke-WebRequest "https://github.com/godotengine/godot-cpp/archive/$GodotCppCommit.zip" -OutFile $zip -UseBasicParsing
    $unpack = Join-Path $Root "native\godot-cpp-unpack"
    Expand-Archive $zip $unpack -Force
    if (Test-Path $cppDir) { Remove-Item $cppDir -Recurse -Force }   # an empty folder, or an older commit
    Move-Item (Join-Path $unpack "godot-cpp-$GodotCppCommit") $cppDir
    Set-Content -Path $cppMark -Value $GodotCppCommit -Encoding ASCII
    Remove-Item $zip
    Remove-Item $unpack -Recurse -Force
    $Rebuild = $true   # other bindings: the module is built against them again
}

# --- 5. the type definitions ---
Step "Type definitions (definitions.json)"
if ($Defs -eq "" -and $saved.ContainsKey("defs") -and $saved["defs"] -ne "" -and (Test-Path $saved["defs"])) {
    $Defs = $saved["defs"]
    Write-Host "Your own file, remembered from the last setup"
}
$ownDefs = ""
if ($Defs -ne "") {
    $Defs = $Defs.Trim().Trim('"')
    if (-not (Test-Path $Defs)) { Fail "No such file: $Defs" }
    $Defs = (Resolve-Path $Defs).Path
    $ownDefs = $Defs
    Write-Host "Using: $Defs"
} else {
    $defsDir = Join-Path $Tools "d4data"
    $Defs = Join-Path $defsDir "definitions.json"
    $have = (Test-Path $Defs) -and ((Get-FileHash $Defs -Algorithm SHA256).Hash.ToUpper() -eq $DefsSha256)
    if ($have) {
        Write-Host "Already in tools\d4data"
    } else {
        New-Item -ItemType Directory -Force $defsDir | Out-Null
        $base = "https://raw.githubusercontent.com/DiabloTools/d4data/$DefsCommit"
        Write-Host "Downloading $base/definitions.json"
        Invoke-WebRequest "$base/definitions.json" -OutFile $Defs -UseBasicParsing
        if ((Get-FileHash $Defs -Algorithm SHA256).Hash.ToUpper() -ne $DefsSha256) { Remove-Item $Defs; Fail "The definitions download does not match its SHA-256: removed" }
        Write-Host "SHA-256 checked"
        try { Invoke-WebRequest "$base/LICENSE" -OutFile (Join-Path $defsDir "LICENSE") -UseBasicParsing } catch { Write-Host "Its LICENSE file could not be downloaded (MIT: see the d4data repository)." -ForegroundColor Yellow }
    }
}
@{ game_dir = $GameDir; defs = $ownDefs } | ConvertTo-Json | Set-Content -Path $Settings -Encoding UTF8

# --- 6. the native module, when it is missing or older than its sources ---
$sources = @("core\src", "native\src", "core\CMakeLists.txt", "native\CMakeLists.txt") | ForEach-Object { Join-Path $Root $_ }
$newest = Get-ChildItem $sources -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$stale = (Test-Path $Library) -and $newest -and ($newest.LastWriteTime -gt (Get-Item $Library).LastWriteTime)
$needBuild = $Rebuild -or $stale -or -not (Test-Path $Library)
if ($needBuild) {
    Step "Build tools"
    # the library cannot be written while a game started from this folder holds it
    $holders = Get-Process -Name "Godot*" -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($GodotDir, [StringComparison]::OrdinalIgnoreCase) }
    if ($holders) { Fail "The game is running (Godot from tools\godot): close it, then run setup again." }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    function Find-VS {
        if (-not (Test-Path $vswhere)) { return $null }
        $path = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        if ($path) { return ($path | Select-Object -First 1) }
        return $null
    }
    $vs = Find-VS
    if ($null -eq $vs) {
        Write-Host "No Visual Studio with the C++ tools (MSVC) found." -ForegroundColor Yellow
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Fail "Install Visual Studio 2022 Build Tools with 'Desktop development with C++', then run setup again." }
        if (-not (Ask "Install Visual Studio 2022 Build Tools (C++, about 6 GB) with winget now?")) { Fail "The native module needs a C++ compiler: run setup again once it is installed." }
        winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-package-agreements --accept-source-agreements `
            --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
        $vs = Find-VS
        if ($null -eq $vs) { Fail "The C++ tools are still not found: run setup again after the installer has finished." }
    }
    Write-Host "Visual Studio: $vs"
    $cmake = (Get-Command cmake -ErrorAction SilentlyContinue).Source
    if (-not $cmake) {
        $bundled = Join-Path $vs "Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
        if (Test-Path $bundled) { $cmake = $bundled }
    }
    if (-not $cmake) {
        if (-not (Ask "CMake is missing. Install it with winget now?")) { Fail "Install CMake 3.17 or later, then run setup again." }
        winget install --id Kitware.CMake -e --accept-package-agreements --accept-source-agreements
        $cmake = Join-Path $env:ProgramFiles "CMake\bin\cmake.exe"
        if (-not (Test-Path $cmake)) { Fail "CMake is still not found: run setup again in a new window." }
    }
    Write-Host "CMake: $cmake"

    if ($stale) { Step "Building the native module (its sources are newer)" } else { Step "Building the native module (a few minutes the first time)" }
    $build = Join-Path $Root "native\build"
    & $cmake -S (Join-Path $Root "native") -B $build
    if ($LASTEXITCODE -ne 0) { Fail "cmake configure failed" }
    & $cmake --build $build --config Release --parallel
    if ($LASTEXITCODE -ne 0) { Fail "cmake build failed" }
} else {
    Step "Native module"
    Write-Host "Up to date (use -Rebuild to build it again)"
}
if (-not (Test-Path $Library)) { Fail "No $Library after the build" }

# --- 7. the project's import and the launcher ---
Step "Importing the project"
# Godot writes notes to its error stream; they are not failures, so they do not stop the setup
$ErrorActionPreference = "Continue"
& $GodotConsole --headless --path $Root --import *> $null
$ErrorActionPreference = "Stop"
Write-Host "Done"

Step "start.cmd"
$launcher = Join-Path $Root "start.cmd"
$lines = @(
    "@echo off",
    "chcp 65001 >nul",   # the paths below are UTF-8
    "rem Written by setup.ps1: starts the game with your game folder. To update, run setup.cmd again.",
    "start """" ""%~dp0tools\godot\Godot_v$GodotVersion-stable_win64.exe"" --path ""%~dp0."" -- --game=""$GameDir"" --defs=""$Defs"""
)
[IO.File]::WriteAllText($launcher, ($lines -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding $false))
Write-Host "Start the game with start.cmd (double-click). To update later, run setup.cmd again."

if (-not $NoShortcut) {
    Step "Shortcut on the desktop"
    # straight to the program: no console window opens on the way
    try {
        $link = Join-Path ([Environment]::GetFolderPath("Desktop")) "Sablewood.lnk"
        $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
        $shortcut.TargetPath = $GodotExe
        $shortcut.Arguments = "--path ""$Root"" -- --game=""$GameDir"" --defs=""$Defs"""
        $shortcut.WorkingDirectory = $Root
        $shortcut.Description = "Sablewood"
        $shortcut.Save()
        Write-Host $link
    } catch {
        Write-Host "It could not be made ($($_.Exception.Message)): use start.cmd." -ForegroundColor Yellow
    }
}

if (-not $NoLaunch) {
    Step "Starting the game"
    Start-Process -FilePath $launcher -WorkingDirectory $Root
}
