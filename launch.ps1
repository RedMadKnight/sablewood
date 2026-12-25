# Starts the newest version: fetches it from the repository (when the working tree has no local
# changes), builds the native module again when its sources are newer than the built library, and
# opens the model viewer (or another scene). Meant for a desktop shortcut:
#
#   powershell -ExecutionPolicy Bypass -File launch.ps1 -GameDir <game folder> -Defs <definitions.json>
#
#   -GameDir <folder>   the game folder with .build.info (else SW_GAME_DIR)
#   -Defs <file>        d4data's definitions.json (else SW_DEFS)
#   -Godot <exe>        Godot 4.7 (else tools\godot from setup.ps1, else Godot on PATH)
#   -Scene <res://...>  the scene to open (default the title menu; its DevTools open the viewers)
#   -Extra "<args>"     more viewer arguments, space-separated (e.g. "--scene=2591584 --play=40,50")
#   -NoUpdate           do not fetch from the repository
param(
    [string]$GameDir = $env:SW_GAME_DIR,
    [string]$Defs = $env:SW_DEFS,
    [string]$Godot = "",
    [string]$Scene = "res://viewer/menu.tscn",
    [string]$Extra = "",
    [switch]$NoUpdate
)
$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$Library = Join-Path $Root "bin\libswnative.windows.template_release.x86_64.dll"
function Step($text) { Write-Host "== $text" -ForegroundColor Cyan }
function Pause-Fail($text) { Write-Host $text -ForegroundColor Red; Read-Host "Press Enter to close"; exit 1 }

# --- 1. the newest version ---
if (-not $NoUpdate -and (Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path (Join-Path $Root ".git"))) {
    Step "Updating"
    $dirty = git -C $Root status --porcelain --untracked-files=no
    if ($dirty) {
        Write-Host "Local changes in the working tree: not updating (they are kept as they are)." -ForegroundColor Yellow
    } else {
        git -C $Root pull --ff-only --quiet
        if ($LASTEXITCODE -ne 0) { Write-Host "Could not update (offline or diverged): starting what is here." -ForegroundColor Yellow }
    }
    Write-Host ("Version: " + (git -C $Root log --oneline -1))
}

# --- 2. the native module, when its sources changed ---
$sources = @("core\src", "native\src", "core\CMakeLists.txt", "native\CMakeLists.txt") | ForEach-Object { Join-Path $Root $_ }
$newest = Get-ChildItem $sources -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not (Test-Path $Library) -or ($newest -and $newest.LastWriteTime -gt (Get-Item $Library).LastWriteTime)) {
    Step "Building the native module"
    $cmake = (Get-Command cmake -ErrorAction SilentlyContinue).Source
    if (-not $cmake) {
        $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
        if (Test-Path $vswhere) {
            $vs = & $vswhere -latest -products * -property installationPath | Select-Object -First 1
            $bundled = Join-Path $vs "Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
            if (Test-Path $bundled) { $cmake = $bundled }
        }
    }
    if (-not $cmake) { Pause-Fail "No CMake: run setup.ps1 first." }
    $build = Join-Path $Root "native\build"
    if (-not (Test-Path (Join-Path $build "CMakeCache.txt"))) {
        & $cmake -S (Join-Path $Root "native") -B $build
        if ($LASTEXITCODE -ne 0) { Pause-Fail "CMake configure failed." }
    }
    & $cmake --build $build --config Release
    if ($LASTEXITCODE -ne 0) { Pause-Fail "The build failed: the error is above." }
}

# --- 3. Godot ---
if ($Godot -eq "") {
    $local = Get-ChildItem (Join-Path $Root "tools\godot") -Filter "Godot_v*_win64.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch "console" } | Select-Object -First 1
    if ($local) { $Godot = $local.FullName }
    elseif (Get-Command godot -ErrorAction SilentlyContinue) { $Godot = (Get-Command godot).Source }
}
if ($Godot -eq "" -or -not (Test-Path $Godot)) { Pause-Fail "No Godot: run setup.ps1, or pass -Godot <exe>." }

$userArgs = @()
if ($GameDir) { $userArgs += "--game=$GameDir" }
if ($Defs) { $userArgs += "--defs=$Defs" }
if ($Extra) { $userArgs += ($Extra -split " " | Where-Object { $_ -ne "" }) }
Step "Starting $Scene"
Start-Process -FilePath $Godot -ArgumentList (@("--path", "`"$Root`"", $Scene, "--") + ($userArgs | ForEach-Object { "`"$_`"" }))
