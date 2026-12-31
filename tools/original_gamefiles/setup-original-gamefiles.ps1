# setup-original-gamefiles.ps1
#
# Populates assets/original_gamefiles/ from an NHL 95 ISO image or an
# extracted NHL 95 installation directory.
#
# Usage:
#   .\setup-original-gamefiles.ps1 [<iso-path-or-dir>] [-Dest <dest-dir>]
#   .\setup-original-gamefiles.ps1 -Path <iso-path-or-dir> [-Dest <dest-dir>]
#
# With no path, graphical dialogs let the user choose between an ISO
# image (file picker) and an installation directory (folder picker).
# Without -Dest, files are installed into assets/original_gamefiles/.
#
# The .bat sibling launches this script.

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Path,

    [string]$Dest
)

$ErrorActionPreference = 'Stop'

# Resolve project root from this script's own location, not the CWD.
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $PSCommandPath }
$rootDir = Resolve-Path (Join-Path $scriptDir '..\..')

$manifestFile = Join-Path $scriptDir 'manifest.txt'
$checksumFile = Join-Path $scriptDir 'manifest.sha256'
$destDir = $Dest
if (-not $destDir) { $destDir = Join-Path $rootDir 'assets\original_gamefiles' }

$copied = 0
$skipped = 0
$errors = @()
$conflicts = @()

function Write-Log {
    param([string]$Message)
    Write-Host ("== " + $Message)
}

function Write-Note {
    param([string]$Message)
    Write-Host ("   " + $Message)
}

function Write-Err {
    param([string]$Message)
    Write-Host ("ERR: " + $Message) -ForegroundColor Red
    $script:errors += $Message
}

# ---------------------------------------------------------------------------
# Cleanup: dismount only an ISO the script mounted itself.
# ---------------------------------------------------------------------------
$mounted = $false
$mountedImage = ''

function Dismount-MountedImage {
    if ($script:mounted -and $script:mountedImage) {
        try {
            Dismount-DiskImage -ImagePath $script:mountedImage -ErrorAction Stop
            Write-Note "Dismounted ISO image: $($script:mountedImage)"
        } catch {
            Write-Err "Failed to dismount ISO image: $($_.Exception.Message)"
        }
        $script:mounted = $false
        $script:mountedImage = ''
    }
}

# ---------------------------------------------------------------------------
# Load manifest + checksums from the script's own directory.
# ---------------------------------------------------------------------------
if (-not (Test-Path $manifestFile)) { throw "Manifest not found: $manifestFile" }
if (-not (Test-Path $checksumFile)) { throw "Checksum file not found: $checksumFile" }

$manifestNames = Get-Content $manifestFile | Where-Object { $_.Trim() -ne '' } | ForEach-Object { $_.TrimEnd("`r") }
if ($manifestNames.Count -eq 0) { throw "Manifest is empty: $manifestFile" }

$expectedHash = @{}
$script:declared = 0
Get-Content $checksumFile | ForEach-Object {
    if ($_ -match '^([0-9a-fA-F]{64})\s+(.+)$') {
        $expectedHash[$matches[2]] = $matches[1]
        $script:declared++
    }
}
if ($declared -ne $manifestNames.Count) {
    throw "Checksum file has $declared entries but manifest lists $($manifestNames.Count) files; refusing to trust checksums."
}

Write-Log "Project root: $rootDir"
Write-Log "Manifest:     $manifestFile ($($manifestNames.Count) files)"
Write-Log "Checksums:    $checksumFile ($declared entries)"
Write-Log "Destination:  $destDir"

# ---------------------------------------------------------------------------
# Select the source: ISO image or installation directory.
# ---------------------------------------------------------------------------
$sourceType = ''
$sourcePath = $Path

if (-not $sourcePath) {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    $choice = [System.Windows.Forms.MessageBox]::Show(
        'Is your source an NHL 95 ISO image?',
        'NHL 95 original game files setup',
        [System.Windows.Forms.MessageBoxButtons]::YesNoCancel)
    switch ($choice) {
        'Yes' {
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Title = 'Select the NHL 95 ISO image'
            $dlg.Filter = 'ISO images (*.iso)|*.iso|All files (*.*)|*.*'
            if ($dlg.ShowDialog() -ne 'OK') { exit 0 }
            $sourceType = 'iso'
            $sourcePath = $dlg.FileName
        }
        'No' {
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            $dlg.Description = 'Select the NHL 95 installation directory'
            if ($dlg.ShowDialog() -ne 'OK') { exit 0 }
            $sourceType = 'dir'
            $sourcePath = $dlg.SelectedPath
        }
        default { exit 0 } # Cancel
    }
}

if (-not $sourceType) {
    if (Test-Path -PathType Container -LiteralPath $sourcePath) { $sourceType = 'dir' }
    elseif (Test-Path -PathType Leaf -LiteralPath $sourcePath) { $sourceType = 'iso' }
    else { throw "Source not found: $sourcePath" }
}

$sourceRoot = ''

try {
    switch ($sourceType) {
        'dir' {
            $sourceRoot = $sourcePath
            Write-Log "Source: $sourceRoot"
        }
        'iso' {
            if (-not (Test-Path -PathType Leaf -LiteralPath $sourcePath)) {
                throw "ISO image not found: $sourcePath"
            }
            # Mount-DiskImage needs the full path of the file.
            $sourcePath = (Resolve-Path -LiteralPath $sourcePath).ProviderPath
            if ((Get-DiskImage -ImagePath $sourcePath).Attached) {
                Write-Log "ISO image is already mounted: $sourcePath"   # and stays mounted afterwards
            } else {
                Write-Log "Mounting ISO image: $sourcePath"
                Mount-DiskImage -ImagePath $sourcePath -StorageType ISO | Out-Null
                $script:mounted = $true
                $script:mountedImage = $sourcePath
            }
            # An ISO is not a disk with a number: its volume is found through the image itself.
            # Windows may need a moment to give it a drive letter.
            $volume = $null
            for ($try = 0; $try -lt 20 -and -not $volume; $try++) {
                if ($try -gt 0) { Start-Sleep -Milliseconds 250 }
                $volume = Get-DiskImage -ImagePath $sourcePath | Get-Volume -ErrorAction SilentlyContinue |
                    Where-Object { $_.DriveLetter } | Select-Object -First 1
            }
            if (-not $volume) {
                throw "The ISO mounted but no drive letter was assigned; cannot locate game files."
            }
            $sourceRoot = "$($volume.DriveLetter):\"
            if (-not (Test-Path -PathType Container $sourceRoot)) {
                throw "Mounted ISO is not accessible at $sourceRoot"
            }
            Write-Log "ISO mounted: $sourceRoot"
        }
        default { throw "Unknown source type: $sourceType" }
    }

    # ---------------------------------------------------------------------------
    # Build a case-insensitive index of the source; reject ambiguous matches.
    # ---------------------------------------------------------------------------
    $index = @{}   # lowercase name -> actual filename
    $ambiguous = @{}
    Get-ChildItem -LiteralPath $sourceRoot -File | ForEach-Object {
        $lower = $_.Name.ToLowerInvariant()
        if ($index.ContainsKey($lower)) {
            if ($index[$lower] -cne $_.Name) { $ambiguous[$lower] = $true }
        } else {
            $index[$lower] = $_.Name
        }
    }

    # ---------------------------------------------------------------------------
    # Pass 1: all required files must exist; ambiguity is rejected.
    # ---------------------------------------------------------------------------
    Write-Log "Pass 1/3: checking that all $($manifestNames.Count) required source files exist..."
    $missing = @()
    $ambiguousNames = @()
    foreach ($name in $manifestNames) {
        $lower = $name.ToLowerInvariant()
        if ($ambiguous.ContainsKey($lower)) {
            $ambiguousNames += $name
        } elseif (-not $index.ContainsKey($lower)) {
            $missing += $name
        }
    }
    if ($missing.Count -gt 0) {
        Write-Err "Missing required source file(s):"
        foreach ($m in $missing) { Write-Err "  $m" }
    }
    if ($ambiguousNames.Count -gt 0) {
        Write-Err "Ambiguous source matches (multiple files differ only by case):"
        foreach ($a in $ambiguousNames) { Write-Err "  $a" }
    }
    if ($missing.Count -gt 0 -or $ambiguousNames.Count -gt 0) {
        throw "Source verification failed before copying anything."
    }
    Write-Log "Pass 1/3: all required files present."

    # ---------------------------------------------------------------------------
    # Pass 2: verify SHA-256 of every source file against the checksums.
    # ---------------------------------------------------------------------------
    Write-Log "Pass 2/3: verifying SHA-256 checksums..."
    $sourceHash = @{}
    $mismatch = @()
    foreach ($name in $manifestNames) {
        $lower = $name.ToLowerInvariant()
        $actual = $index[$lower]
        $srcFile = Join-Path $sourceRoot $actual
        $hash = (Get-FileHash -LiteralPath $srcFile -Algorithm SHA256).Hash
        $sourceHash[$lower] = $hash
        if ($hash -ne $expectedHash[$name]) {
            $mismatch += $name
        }
    }
    if ($mismatch.Count -gt 0) {
        Write-Err "Source checksum mismatch(es):"
        foreach ($m in $mismatch) {
            Write-Err "  $m (expected $($expectedHash[$m]), got $($sourceHash[$m.ToLowerInvariant()]))"
        }
        throw "Source checksum verification failed before copying anything."
    }
    Write-Log "Pass 2/3: all checksums verified."

    # ---------------------------------------------------------------------------
    # Pass 3a: detect destination conflicts before copying anything.
    # Never overwrite a differing destination file; never delete files.
    # ---------------------------------------------------------------------------
    Write-Log "Pass 3/3: checking destination conflicts..."
    $skipList = @()
    $conflicts = @()
    foreach ($name in $manifestNames) {
        $destFile = Join-Path $destDir $name   # exact capitalization from the manifest
        if (Test-Path $destFile) {
            if (-not ((Get-Item -LiteralPath $destFile) -is [System.IO.FileInfo])) {
                $conflicts += $name
                continue
            }
            $destHash = (Get-FileHash -Path $destFile -Algorithm SHA256).Hash
            if ($destHash -eq $sourceHash[$name.ToLowerInvariant()]) {
                $skipList += $name
            } else {
                $conflicts += $name
            }
        }
    }
    if ($conflicts.Count -gt 0) {
        Write-Err "Destination conflict(s) - will not overwrite:"
        foreach ($c in $conflicts) { Write-Err "  $(Join-Path $destDir $c)" }
        throw "Installation aborted due to destination conflict(s)."
    }

    # ---------------------------------------------------------------------------
    # Pass 3b: copy missing files, skip identical ones.
    # ---------------------------------------------------------------------------
    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir | Out-Null }

    $script:skipped = $skipList.Count
    foreach ($name in $manifestNames) {
        $lower = $name.ToLowerInvariant()
        $actual = $index[$lower]
        $srcFile = Join-Path $sourceRoot $actual
        $destFile = Join-Path $destDir $name   # exact capitalization from the manifest

        if (Test-Path $destFile) {
            Write-Note "skip (identical): $name"
            continue
        }
        Copy-Item -LiteralPath $srcFile -Destination $destFile
        Write-Note "copy: $name"
        $script:copied++
    }
}
finally {
    Dismount-MountedImage
}

# ---------------------------------------------------------------------------
# Final result
# ---------------------------------------------------------------------------
Write-Log '------------------------------------------------------------'
Write-Log 'Setup complete.'
Write-Log "Source:      $sourceRoot"
Write-Log "Destination: $destDir"
Write-Log "Required:    $($manifestNames.Count)"
Write-Log "Copied:      $script:copied"
Write-Log "Skipped:     $script:skipped (already identical)"
if ($conflicts.Count -gt 0) {
    Write-Log "Conflicts:   $($conflicts.Count) (not overwritten):"
    foreach ($c in $conflicts) { Write-Log "  $c" }
}
if ($errors.Count -gt 0) {
    Write-Log "Errors:      $($errors.Count)"
}
if ($errors.Count -gt 0 -or $conflicts.Count -gt 0) {
    Write-Log 'RESULT:      FAILED'
    exit 1
}
Write-Log 'RESULT:      OK'
