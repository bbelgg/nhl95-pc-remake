#!/usr/bin/env bash
#
# setup-original-gamefiles.sh
#
# Populates assets/original_gamefiles/ from an NHL 95 ISO image or an
# extracted NHL 95 installation directory.
#
# Usage:
#   setup-original-gamefiles.sh [--iso <iso-path> | --dir <install-dir>]
#   setup-original-gamefiles.sh <iso-path-or-dir>
#
# With no argument the source type is detected from the argument: an
# existing directory is treated as an installation directory, anything
# else (a file) is treated as an ISO image to mount.
#
# ISO images are mounted read-only with hdiutil (macOS), udisksctl or
# mount -o loop (Linux); if none of those is available the ISO is extracted
# with 7z instead, which needs no administrator rights.
#
# Requires bash 3.2+ (the macOS system bash works), sha256sum or shasum, and
# one of the mount helpers above (or 7z).

set -uo pipefail

# Kept compatible with bash 3.2 (the macOS system bash): no associative
# arrays, mapfile or ${var,,}.
if [ -z "${BASH_VERSION:-}" ]; then
    printf 'ERR: this script must be run with bash.\n' >&2
    exit 1
fi

lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d' ' -f1
    else
        shasum -a 256 "$1" | cut -d' ' -f1
    fi
}

# ---------------------------------------------------------------------------
# Resolve project root from this script's own location, not the CWD.
# ---------------------------------------------------------------------------
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root_dir="$(cd "$script_dir/../.." && pwd)"

manifest_file="$script_dir/manifest.txt"
checksum_file="$script_dir/manifest.sha256"
dest_dir="$root_dir/assets/original_gamefiles"

tmp_root="${TMPDIR:-/tmp}"

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
source_root=""
mount_kind=""      # udisks | loop | hdiutil | 7z | ""
mount_dev=""       # loop device, when udisks path was used
mount_dir=""       # mount point, when loop path was used
mounted=0          # 1 only after the script successfully mounted an ISO

copied=0
skipped=0
errors=()
warnings=()

log()  { printf '== %s\n' "$*"; }
err()  { printf 'ERR: %s\n' "$*" >&2; errors+=("$*"); }
note() { printf '   %s\n' "$*"; }

# ---------------------------------------------------------------------------
# Cleanup: unmount and remove anything the script mounted itself.
# Never touches images or mount points the script did not create.
# ---------------------------------------------------------------------------
cleanup() {
    if [ "$mounted" = "1" ] && [ -n "$mount_kind" ]; then
        case "$mount_kind" in
            udisks)
                if [ -n "$mount_dev" ]; then
                    udisksctl unmount -b "$mount_dev" >/dev/null 2>&1 || true
                    udisksctl loop-delete -b "$mount_dev" >/dev/null 2>&1 || true
                fi
                ;;
            loop)
                if [ -n "$mount_dir" ]; then
                    sudo umount "$mount_dir" >/dev/null 2>&1 || umount "$mount_dir" >/dev/null 2>&1 || true
                fi
                ;;
            hdiutil)
                if [ -n "$mount_dev" ]; then
                    hdiutil detach "$mount_dev" >/dev/null 2>&1 || true
                fi
                ;;
            7z)
                # An extracted tree, not a mount: just remove it.
                ;;
        esac
        if [ -n "$mount_dir" ] && [ -d "$mount_dir" ]; then
            if [ "$mount_kind" = "7z" ]; then
                rm -rf "$mount_dir"
            else
                rmdir "$mount_dir" >/dev/null 2>&1 || true
            fi
        fi
    fi
}
trap 'cleanup; [ -n "${checksum_index:-}" ] && rm -f "$checksum_index"; [ -n "${source_index:-}" ] && rm -f "$source_index"' EXIT

die() {
    err "$*"
    log "Installation aborted."
    exit 1
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
source_path=""
source_type=""   # iso | dir | "" (auto-detect)

usage() {
    cat <<EOF
Usage: $(basename "${BASH_SOURCE[0]}") [--iso <iso-path> | --dir <install-dir>]
                          [<iso-path-or-dir>]

Populate assets/original_gamefiles/ from an NHL 95 ISO image or an
extracted NHL 95 installation directory.

Options:
  --iso <path>   Mount and use the given ISO image as the source.
  --dir <path>   Use the given extracted installation directory as the source.
  --dest <path>  Destination directory (default: assets/original_gamefiles/).
  -h, --help     Show this help.

Without options, a single positional argument is accepted; an existing
directory is treated as an installation directory, a file as an ISO image.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --iso)
            source_type=iso
            source_path="${2:-}"
            shift 2
            ;;
        --dir)
            source_type=dir
            source_path="${2:-}"
            shift 2
            ;;
        --dest)
            dest_dir="${2:-}"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --*)
            die "Unknown option: $1"
            ;;
        *)
            if [ -z "$source_path" ]; then
                source_path="$1"
                source_type=""
            else
                die "Unexpected argument: $1"
            fi
            shift
            ;;
    esac
done

if [ -z "$source_path" ]; then
    die "No source specified. Provide an ISO path or installation directory."
fi

# ---------------------------------------------------------------------------
# Load manifest + checksums from the script's own directory.
# ---------------------------------------------------------------------------
if [ ! -f "$manifest_file" ]; then die "Manifest not found: $manifest_file"; fi
if [ ! -f "$checksum_file" ]; then die "Checksum file not found: $checksum_file"; fi

manifest_names=()
while IFS= read -r line; do
    manifest_names+=("$line")
done < <(grep -v '^[[:space:]]*$' "$manifest_file" | sed 's/\r$//')
if [ "${#manifest_names[@]}" -eq 0 ]; then die "Manifest is empty: $manifest_file"; fi

# Checksums as "name<TAB>hash" lines, looked up with expected_hash_of.
checksum_index="$(mktemp "$tmp_root/nhl95-sums.XXXXXX")" || die "Cannot create temp file"
declared=0
while IFS= read -r line; do
    [ -n "$line" ] || continue
    hash="${line%% *}"
    rest="${line#*  }"
    name="${rest%$'\r'}"
    [ -n "$name" ] || continue
    printf '%s\t%s\n' "$name" "$hash" >> "$checksum_index"
    declared=$((declared + 1))
done < "$checksum_file"

expected_hash_of() {
    awk -F '\t' -v n="$1" '$1 == n { print $2; exit }' "$checksum_index"
}

if [ "$declared" -ne "${#manifest_names[@]}" ]; then
    die "Checksum file has $declared entries but manifest lists ${#manifest_names[@]} files; refusing to trust checksums."
fi

log "Project root: $root_dir"
log "Manifest:     $manifest_file (${#manifest_names[@]} files)"
log "Checksums:    $checksum_file ($declared entries)"
log "Destination:  $dest_dir"

# ---------------------------------------------------------------------------
# Resolve the source (directory or mounted ISO).
# ---------------------------------------------------------------------------
mount_iso_udisks() {
    local iso="$1" out dev mp
    command -v udisksctl >/dev/null 2>&1 || return 1
    out="$(udisksctl loop-setup -f "$iso" 2>&1)" || return 1
    dev="$(printf '%s\n' "$out" | grep -Eo '/dev/loop[0-9]+' | head -n 1)"
    [ -n "$dev" ] || return 1
    if ! udisksctl mount -b "$dev" >/dev/null 2>&1; then
        udisksctl loop-delete -b "$dev" >/dev/null 2>&1 || true
        return 1
    fi
    mp="$(findmnt -o TARGET -S "$dev" -n 2>/dev/null | head -n 1)"
    if [ -z "$mp" ]; then
        udisksctl unmount -b "$dev" >/dev/null 2>&1 || true
        udisksctl loop-delete -b "$dev" >/dev/null 2>&1 || true
        return 1
    fi
    source_root="$mp"
    mount_kind=udisks
    mount_dev="$dev"
    mount_dir="$mp"
    mounted=1
    return 0
}

mount_iso_loop() {
    local iso="$1"
    mount_dir="$(mktemp -d "$tmp_root/nhl95-iso-mount.XXXXXX")" || return 1
    if sudo mount -o loop,ro "$iso" "$mount_dir" >/dev/null 2>&1; then
        source_root="$mount_dir"
        mount_kind=loop
        mounted=1
        return 0
    fi
    if mount -o loop,ro "$iso" "$mount_dir" >/dev/null 2>&1; then
        source_root="$mount_dir"
        mount_kind=loop
        mounted=1
        return 0
    fi
    rmdir "$mount_dir" >/dev/null 2>&1 || true
    mount_dir=""
    return 1
}

mount_iso_hdiutil() {
    # macOS: attach the ISO read-only at a private mount point (no sudo needed).
    local iso="$1"
    command -v hdiutil >/dev/null 2>&1 || return 1
    mount_dir="$(mktemp -d "$tmp_root/nhl95-iso-mount.XXXXXX")" || return 1
    local out dev
    out="$(hdiutil attach -readonly -nobrowse -mountpoint "$mount_dir" "$iso" 2>&1)" || {
        rmdir "$mount_dir" >/dev/null 2>&1 || true
        mount_dir=""
        return 1
    }
    dev="$(printf '%s\n' "$out" | awk '/^[[:space:]]*\/dev\//{print $1; exit}')"
    source_root="$mount_dir"
    mount_kind=hdiutil
    mount_dev="$dev"
    mounted=1
    return 0
}

extract_iso_7z() {
    # Cross-platform fallback (no admin rights): extract the ISO with 7z.
    local iso="$1"
    command -v 7z >/dev/null 2>&1 || command -v 7za >/dev/null 2>&1 || return 1
    local seven
    seven="$(command -v 7z || command -v 7za)"
    mount_dir="$(mktemp -d "$tmp_root/nhl95-iso-extract.XXXXXX")" || return 1
    if ! "$seven" x -y -o"$mount_dir" "$iso" >/dev/null 2>&1; then
        rm -rf "$mount_dir"
        mount_dir=""
        return 1
    fi
    source_root="$mount_dir"
    mount_kind=7z
    mounted=1
    return 0
}

resolve_source() {
    local path="$1" type="$2"

    if [ -z "$type" ]; then
        if [ -d "$path" ]; then type=dir
        elif [ -f "$path" ]; then type=iso
        else die "Source not found: $path"
        fi
    fi

    case "$type" in
        dir)
            source_root="$path"
            ;;
        iso)
            if [ ! -f "$path" ]; then die "ISO image not found: $path"; fi
            log "Mounting ISO image: $path"
            if [ "$(uname -s)" = "Darwin" ] && mount_iso_hdiutil "$path"; then
                log "ISO attached (hdiutil): $source_root"
            elif mount_iso_udisks "$path"; then
                log "ISO mounted (udisks): $source_root"
            elif mount_iso_loop "$path"; then
                log "ISO mounted (loop): $source_root"
            elif extract_iso_7z "$path"; then
                log "ISO extracted with 7z (read-only copy): $source_root"
            else
                die "Failed to access ISO image: $path (tried hdiutil, udisksctl, mount -o loop,ro and 7z). Install 7z (https://www.7-zip.org) for a no-admin fallback, or mount the ISO yourself and pass its directory with --dir."
            fi
            ;;
        *)
            die "Unknown source type: $type"
            ;;
    esac

    if [ ! -d "$source_root" ]; then die "Source directory is not accessible: $source_root"; fi
    log "Source: $source_root"
}

resolve_source "$source_path" "$source_type"

# ---------------------------------------------------------------------------
# Build a case-insensitive index of the source tree; reject ambiguity.
# ---------------------------------------------------------------------------
# "lowercase<TAB>actual" for every top-level file of the source.
source_index="$(mktemp "$tmp_root/nhl95-src.XXXXXX")" || die "Cannot create temp file"
while IFS= read -r -d '' f; do
    base="${f##*/}"
    printf '%s\t%s\n' "$(lc "$base")" "$base" >> "$source_index"
done < <(find "$source_root" -maxdepth 1 -type f -print0 2>/dev/null | sort -z)

# Prints the actual source filename for a lowercase name; returns 1 if absent,
# 2 if several files differ only by case.
src_actual_of() {
    awk -F '\t' -v n="$1" '$1 == n { c++; a = $2 } END { if (c == 0) exit 1; if (c > 1) exit 2; print a }' "$source_index"
}

# ---------------------------------------------------------------------------
# Pass 1: every required file must be present (case-insensitive match).
# Ambiguous matches are rejected rather than picking arbitrarily.
# ---------------------------------------------------------------------------
log "Pass 1/3: checking that all ${#manifest_names[@]} required source files exist..."
missing=()
ambiguous=()
src_actual=()   # parallel to manifest_names
for i in "${!manifest_names[@]}"; do
    name="${manifest_names[$i]}"
    actual="$(src_actual_of "$(lc "$name")")"
    case $? in
        0) src_actual[$i]="$actual" ;;
        2) ambiguous+=("$name") ;;
        *) missing+=("$name") ;;
    esac
done

if [ "${#missing[@]}" -gt 0 ]; then
    err "Missing required source file(s):"
    for m in "${missing[@]}"; do err "  $m"; done
fi
if [ "${#ambiguous[@]}" -gt 0 ]; then
    err "Ambiguous source matches (multiple files differ only by case):"
    for a in "${ambiguous[@]}"; do err "  $a"; done
fi
if [ "${#missing[@]}" -gt 0 ] || [ "${#ambiguous[@]}" -gt 0 ]; then
    die "Source verification failed before copying anything."
fi
log "Pass 1/3: all required files present."

# ---------------------------------------------------------------------------
# Pass 2: verify SHA-256 of every source file against the checksums.
# ---------------------------------------------------------------------------
log "Pass 2/3: verifying SHA-256 checksums..."
src_hash=()   # parallel to manifest_names
mismatch=()
for i in "${!manifest_names[@]}"; do
    name="${manifest_names[$i]}"
    src_file="$source_root/${src_actual[$i]}"
    actual_hash="$(sha256_of "$src_file")" || { err "Cannot read source file: $src_file"; continue; }
    src_hash[$i]="$actual_hash"
    expected="$(expected_hash_of "$name")"
    if [ "$actual_hash" != "$expected" ]; then
        mismatch+=("$name (expected $expected, got $actual_hash)")
    fi
done

if [ "${#mismatch[@]}" -gt 0 ]; then
    err "Source checksum mismatch(es):"
    for m in "${mismatch[@]}"; do
        err "  $m"
    done
    die "Source checksum verification failed before copying anything."
fi
log "Pass 2/3: all checksums verified."

# ---------------------------------------------------------------------------
# Pass 3a: detect destination conflicts before copying anything.
# Never overwrite a differing destination file; never delete files.
# ---------------------------------------------------------------------------
log "Pass 3/3: checking destination conflicts..."
skip_list=()
conflict=()
for i in "${!manifest_names[@]}"; do
    name="${manifest_names[$i]}"
    dest_file="$dest_dir/$name"
    if [ -e "$dest_file" ]; then
        if [ ! -f "$dest_file" ]; then
            conflict+=("$name")
            continue
        fi
        dest_hash="$(sha256_of "$dest_file")"
        if [ "$dest_hash" = "${src_hash[$i]}" ]; then
            skip_list+=("$name")
        else
            conflict+=("$name")
        fi
    fi
done

if [ "${#conflict[@]}" -gt 0 ]; then
    err "Destination conflict(s) - will not overwrite:"
    for c in "${conflict[@]}"; do err "  $dest_dir/$c"; done
    die "Installation aborted due to destination conflict(s)."
fi

# ---------------------------------------------------------------------------
# Pass 3b: copy missing files, skip identical ones.
# ---------------------------------------------------------------------------
mkdir -p "$dest_dir"
skipped=${#skip_list[@]}
for i in "${!manifest_names[@]}"; do
    name="${manifest_names[$i]}"
    dest_file="$dest_dir/$name"
    if [ -e "$dest_file" ]; then
        note "skip (identical): $name"
        continue
    fi
    src_file="$source_root/${src_actual[$i]}"
    if cp "$src_file" "$dest_file"; then
        note "copy: $name"
        copied=$((copied + 1))
    else
        err "Failed to copy: $name"
    fi
done

# ---------------------------------------------------------------------------
# Final result
# ---------------------------------------------------------------------------
log "------------------------------------------------------------"
log "Setup complete."
log "Source:      $source_root"
log "Destination: $dest_dir"
log "Required:    ${#manifest_names[@]}"
log "Copied:      $copied"
log "Skipped:     $skipped (already identical)"
if [ "${#conflict[@]}" -gt 0 ]; then
    log "Conflicts:   ${#conflict[@]} (not overwritten):"
    for c in "${conflict[@]}"; do log "  $c"; done
fi
if [ "${#errors[@]}" -gt 0 ]; then
    log "Errors:      ${#errors[@]}"
fi
if [ "${#errors[@]}" -gt 0 ] || [ "${#conflict[@]}" -gt 0 ]; then
    log "RESULT:      FAILED"
    exit 1
fi
log "RESULT:      OK"
