# setup.ps1 - one-command setup of the NHL Hockey 95 PC mod from your own NHL Hockey 95 PC files.
#
# This is the top-level entry point for Windows (PowerShell). It:
#
#   1. Copies the required original game data files (and HOCKEY.EXE) from your
#      NHL 95 ISO image or installed game directory into assets\original_gamefiles\
#      (kept local and untracked), verifying every file's SHA-256.
#   2. Runs the extraction tooling to generate the two EA-derived data files the
#      game loads at startup:
#           data\exe_data.bin
#           data\tables.json
#      and verifies their SHA-256 against the reference release.
#   3. Optionally extracts the nine original NHL 95 Image Gallery images from
#      the copied game files into assets\exports\ (kept local, never committed).
#      This step needs Godot 4.6 on PATH (or NHL_GODOT); it is skipped with a
#      note when Godot is not available, and it never fails the setup.
#   4. Makes the HD graphics (docs/HD.md) in build\hd-web\pack from hd\pack and
#      your game files. It needs Godot too, and never fails the setup.
#
# The original game files, the generated data and the gallery images stay on
# your machine; nothing is committed or distributed. After setup, the game runs
# without the ISO, Python or the extraction tools.
#
# Usage:
#   .\setup.ps1 -Iso D:\NHL95.iso
#   .\setup.ps1 -Dir C:\Games\NHL95
#   .\setup.ps1 D:\NHL95.iso          # auto-detected: file = ISO, folder = install
#   .\setup.ps1                        # re-generate data\ from an already copied
#                                      # assets\original_gamefiles\HOCKEY.EXE
#
# Options:
#   -Iso <path>      Source is an ISO image.
#   -Dir <path>      Source is an installed game directory.
#   -Path <path>     Source path, type auto-detected (positional also works).
#   -OutDir <dir>    Where data\exe_data.bin and data\tables.json are written
#                    (default: data).
#   -NoVerify        Do not compare the generated files against the reference
#                    digests (use for a different language release / patch).
#
# Requirements: PowerShell 5.1+ (built into Windows 10/11) and Python 3.8+
# (https://www.python.org/downloads/). The game-file copy uses Mount-DiskImage,
# which is part of Windows; no administrator rights are normally required.

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Path,

    [string]$Iso,
    [string]$Dir,
    [string]$OutDir = 'data',
    [switch]$NoVerify
)

$ErrorActionPreference = 'Stop'

$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $PSCommandPath }
$rootDir = Resolve-Path (Join-Path $scriptDir '.')
$copier = Join-Path $scriptDir 'tools\original_gamefiles\setup-original-gamefiles.ps1'
$extract = Join-Path $scriptDir 'tools\extract\extract.py'
$gameFiles = Join-Path $rootDir 'assets\original_gamefiles'

function Write-Log { param([string]$Message) Write-Host ("== " + $Message) }
function Die { param([string]$Message) Write-Host ("ERR: " + $Message) -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------------------
# 0. Prerequisites
# ---------------------------------------------------------------------------
if (-not (Test-Path $copier)) { Die "Copier not found: $copier" }
if (-not (Test-Path $extract)) { Die "Extraction script not found: $extract" }

$python = $null
foreach ($candidate in @('py', 'python3', 'python')) {
    if (-not (Get-Command $candidate -ErrorAction SilentlyContinue)) { continue }
    # Windows has a python.exe of its own that only opens the Store: it fails here.
    try { & $candidate -c 'import sys; sys.exit(sys.version_info < (3, 8))' } catch { continue }
    if ($LASTEXITCODE -eq 0) { $python = $candidate; break }
}
if (-not $python) {
    Die "Python was not found. Install Python 3.8 or newer from https://www.python.org/downloads/ (tick 'Add Python to PATH')."
}

# ---------------------------------------------------------------------------
# Resolve the source (ISO, directory, or already-installed game files)
# ---------------------------------------------------------------------------
$sourcePath = $null
$sourceType = $null
if ($Iso) { $sourceType = 'iso'; $sourcePath = $Iso }
elseif ($Dir) { $sourceType = 'dir'; $sourcePath = $Dir }
elseif ($Path) { $sourcePath = $Path }

if (-not $sourcePath) {
    $installedExe = Join-Path $gameFiles 'HOCKEY.EXE'
    if (Test-Path $installedExe) {
        Write-Log "No source given; using already-installed $installedExe"
    } else {
        Die "No source given and $installedExe is missing. Pass your NHL 95 ISO with -Iso or game directory with -Dir."
    }
} else {
    if (-not $sourceType) {
        if (Test-Path -PathType Container -LiteralPath $sourcePath) { $sourceType = 'dir' }
        elseif (Test-Path -PathType Leaf -LiteralPath $sourcePath) { $sourceType = 'iso' }
        else { Die "Source not found: $sourcePath" }
    }
    Write-Log "Step 1/4: copying original game files from $sourcePath"
    # The copier throws on any verification/copy failure (which stops this script,
    # because $ErrorActionPreference is 'Stop') and exits non-zero on other errors:
    # `exit` in a script that is called ends that script only.
    $global:LASTEXITCODE = 0
    & $copier $sourcePath
    if ($LASTEXITCODE -ne 0) { Die "Copying the original game files failed. See the messages above." }
}

$exe = Join-Path $gameFiles 'HOCKEY.EXE'
if (-not (Test-Path $exe)) {
    Die "HOCKEY.EXE was not found in $gameFiles. It is required to generate the data files."
}

# ---------------------------------------------------------------------------
# Generate data\exe_data.bin and data\tables.json
# ---------------------------------------------------------------------------
Write-Log "Step 2/4: generating data files from HOCKEY.EXE"
$extractArgs = @($extract, '--exe', $exe, '--out-dir', $OutDir)
if ($NoVerify) { $extractArgs += '--no-verify' }
& $python @extractArgs
if ($LASTEXITCODE -ne 0) { Die "Extraction failed. See the messages above." }

# ---------------------------------------------------------------------------
# 3. Extract the nine original Image Gallery images (optional; needs Godot)
# ---------------------------------------------------------------------------
# These are EA images extracted from the user's own game files, so like the game
# files themselves they stay local and are never committed. Best-effort: a
# missing Godot or a missing gallery bank leaves the in-game gallery empty (it
# shows its own "(no images available)" state) but the installation is still
# complete and playable, so failures never abort setup.
$exporter = Join-Path $scriptDir 'tools\export_bkgd.gd'
$exportsDir = Join-Path $rootDir 'assets\exports'
$galleryStatus = 'skipped'
$godot = $null
if (-not (Test-Path $exporter)) {
    Write-Log "Step 3/4: skipping Image Gallery extraction (tools\export_bkgd.gd not found)"
} else {
    $godot = $env:NHL_GODOT
    if (-not $godot) {
        foreach ($candidate in @('godot', 'godot4')) {
            if (Get-Command $candidate -ErrorAction SilentlyContinue) { $godot = $candidate; break }
        }
    }
    if (-not $godot) {
        Write-Log "Step 3/4: skipping Image Gallery extraction (Godot not found on PATH and NHL_GODOT is not set)"
        Write-Log "          Install Godot 4.6 and re-run .\setup.ps1, or run:"
        Write-Log "            godot --path `"$rootDir`" --headless --script tools/export_bkgd.gd -- --gallery"
    } else {
        Write-Log "Step 3/4: extracting the NHL 95 Image Gallery images from your game files"
        # tools/export_bkgd.gd resolves the game directory itself: NHL_GAME_DIR
        # when set, otherwise the project's assets\original_gamefiles.
        $gameDirForGallery = if ($env:NHL_GAME_DIR) { $env:NHL_GAME_DIR } else { $gameFiles }
        $env:NHL_GAME_DIR = $gameDirForGallery
        # Exit codes from the exporter: 0 ok, 1 unusable sources, 2 pre-existing
        # conflicting file(s), 3 publication failure (rolled back).
        # Godot for Windows is a program with a window of its own: called with `&`,
        # PowerShell would neither wait for it nor get its exit code. Start-Process
        # joins the arguments with spaces, so the path brings its own quotes.
        $rc = -1
        try {
            $run = Start-Process -FilePath $godot -NoNewWindow -Wait -PassThru -ArgumentList (
                '--headless --path "{0}" --script tools/export_bkgd.gd -- --gallery' -f "$rootDir".TrimEnd('\'))
            $rc = $run.ExitCode
        } catch {
            Write-Log "          Godot could not be started: $($_.Exception.Message)"
        }
        $galleryNames = @('ctbkgd_bkgd', 'easndesk_desk', 'eadesk0_desk', 'eadesk1_desk', 'eadesk2_desk',
            'arena_rink', 'embnhl_bkgd', 'embscup_bkgd', 'lockroom_room')
        $present = 0
        foreach ($n in $galleryNames) {
            if (Test-Path (Join-Path $exportsDir "$n.png")) { $present++ }
        }
        if ($rc -eq 0 -and $present -eq $galleryNames.Count) {
            $galleryStatus = 'ok'
            Write-Log "          NHL 95 Image Gallery: $($galleryNames.Count)/$($galleryNames.Count) original images in assets\exports (local, not committed)."
        } elseif ($rc -eq 2) {
            $galleryStatus = 'conflict'
            Write-Log "          NHL 95 Image Gallery: not extracted - conflicting pre-existing file(s) in"
            Write-Log "          assets\exports (paths above). Nothing was published and your files were not"
            Write-Log "          overwritten. Move or remove the listed paths and re-run .\setup.ps1 to extract"
            Write-Log "          the original images."
        } elseif ($rc -eq 3) {
            $galleryStatus = 'failed'
            Write-Log "          NHL 95 Image Gallery: publication failed and was rolled back; see the"
            Write-Log "          messages above for the failing path. Nothing was left half-written."
            Write-Log "          Fix the cause (permissions, disk space) and re-run .\setup.ps1."
        } elseif ($rc -ne 0) {
            # Extraction/publication genuinely failed this run (bad or missing
            # source, unusable bank). Files already on disk are leftovers, not a success.
            $galleryStatus = 'failed'
            Write-Log "          NHL 95 Image Gallery: extraction failed; see the messages above."
            Write-Log "          Supply the original gallery banks (CTBKGD, EASNDESK, EADESK0-2, ARENA,"
            Write-Log "          EMBNHL, EMBSCUP, LOCKROOM, EMBPAL) with your own copy of the game and re-run .\setup.ps1."
        } else {
            $galleryStatus = 'partial'
            Write-Log "          NHL 95 Image Gallery: $present/$($galleryNames.Count) images present in assets\exports; see the messages above."
            Write-Log "          The gallery will show the images that were extracted."
        }
    }
}

# ---------------------------------------------------------------------------
# 4. Make the HD graphics (optional; needs Godot)
# ---------------------------------------------------------------------------
# A few of their pictures are the original game's, enlarged from the user's own
# files. They stay local. Without them the game has its classic graphics.
$hdStatus = 'none (skipped; needs Godot)'
if ($godot) {
    Write-Log 'Step 4/4: making the HD graphics'
    $env:NHL_GODOT = $godot
    & $python (Join-Path $scriptDir 'tools\web\pack-hd.py')
    if ($LASTEXITCODE -eq 0) { $hdStatus = 'build\hd-web\pack (local, not committed)' } else { $hdStatus = 'none (failed; see above)' }
} else {
    Write-Log 'Step 4/4: skipping the HD graphics (Godot not found; run tools\web\pack-hd.py later)'
}

Write-Log '------------------------------------------------------------'
Write-Log 'Setup complete.'
Write-Log "  Original game files: $gameFiles (local, not distributed)"
Write-Log "  Generated data:      $(Join-Path $OutDir 'exe_data.bin'), $(Join-Path $OutDir 'tables.json')"
switch ($galleryStatus) {
    'ok'       { Write-Log "  Image Gallery:       assets\exports ($($galleryNames.Count)/$($galleryNames.Count) original images, local, not committed)" }
    'partial'  { Write-Log "  Image Gallery:       assets\exports (partial; see above)" }
    'conflict' { Write-Log "  Image Gallery:       assets\exports (conflicting pre-existing file(s); nothing extracted; see above)" }
    'failed'   { Write-Log "  Image Gallery:       empty (extraction failed; see above)" }
    default    { Write-Log "  Image Gallery:       empty (skipped; needs Godot and the original gallery banks)" }
}
Write-Log "  HD graphics:         $hdStatus"
Write-Log 'You can now run the game with Godot; the ISO is no longer needed.'
