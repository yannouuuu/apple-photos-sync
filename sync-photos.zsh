#!/bin/zsh
set -euo pipefail

SOURCE_DIR="${HOME}/Pictures/Photos"
ROOT_FOLDER="Photos"
RUN=0
RESET=0
CHUNK_SIZE=50
MANIFEST_DIR="${HOME}/.local/share/sync-photos"
MANIFEST="${MANIFEST_DIR}/imported.txt"

usage() {
  cat <<'EOF'
Usage:
  sync-photos [--run] [--source PATH] [--root NAME] [--reset]

Syncs a folder tree into Photos.app as referenced albums.
Only imports NEW files — already-imported files are tracked and skipped.

Flags:
  --run       Actually import (default is dry run)
  --dry-run   Preview only, no changes (default)
  --reset     Clear the import manifest to re-import everything
  --source    Root folder to scan (default: ~/Pictures/Photos)
  --root      Name of the top-level folder in Photos.app (default: Photos)
  -h, --help  Show this help

Examples:
  sync-photos                  # preview what's new
  sync-photos --run            # import only new files
  sync-photos --reset --run    # clear manifest and re-import everything
EOF
}

while (($#)); do
  case "$1" in
    --run)      RUN=1;   shift ;;
    --dry-run)  RUN=0;   shift ;;
    --reset)    RESET=1; shift ;;
    --source)   SOURCE_DIR="${2:?Missing value for --source}"; shift 2 ;;
    --root)     ROOT_FOLDER="${2:?Missing value for --root}";  shift 2 ;;
    -h|--help)  usage; exit 0 ;;
    *)          print -u2 "Unknown argument: $1"; usage; exit 2 ;;
  esac
done

if [[ ! -d "$SOURCE_DIR" ]]; then
  print -u2 "Source folder not found: $SOURCE_DIR"
  exit 1
fi

# --- Manifest setup ---
mkdir -p "$MANIFEST_DIR"

if (( RESET )); then
  rm -f "$MANIFEST"
  print "✓ Manifest cleared — all files will be treated as new."
  print ""
fi

# Load already-imported fingerprints into an associative array for O(1) lookup
# Fingerprint = "basename:filesize" — survives folder renames
typeset -A imported
if [[ -f "$MANIFEST" ]]; then
  while IFS= read -r line; do
    imported[$line]=1
  done < "$MANIFEST"
fi

# Compute fingerprint for a file: "basename:size_in_bytes"
fingerprint() {
  local f="$1"
  local name="${f:t}"  # zsh basename
  local size
  size=$(stat -f '%z' "$f" 2>/dev/null) || size=0
  print -r -- "${name}:${size}"
}

is_media_expr=(
  -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o
  -iname '*.heic' -o -iname '*.heif' -o
  -iname '*.tif' -o -iname '*.tiff' -o -iname '*.gif' -o
  -iname '*.mov' -o -iname '*.mp4' -o -iname '*.m4v' -o
  -iname '*.avi' -o -iname '*.mts' -o -iname '*.m2ts' -o
  -iname '*.3gp' -o -iname '*.dng' -o -iname '*.raw' -o
  -iname '*.cr2' -o -iname '*.nef' -o -iname '*.arw' -o -iname '*.rw2'
)

total_dirs=0
total_new=0
total_skipped=0

print "Source: $SOURCE_DIR"
print "Photos root folder: $ROOT_FOLDER"
print "Manifest: $MANIFEST (${#imported[@]} fichiers déjà importés)"
if (( RUN )); then
  print "Mode: ▶ RUN — Photos will be modified."
else
  print "Mode: 👁 DRY RUN — nothing will be changed. Use --run to import."
fi
print ""

# --- AppleScript helper (written once, reused for all chunks) ---
APPLESCRIPT_HELPER=""
if (( RUN )); then
  APPLESCRIPT_HELPER="$(mktemp /tmp/photos-import-helper.XXXXXX)"
  cat > "$APPLESCRIPT_HELPER" << 'APPLESCRIPT'
on run argv
	if (count of argv) < 3 then error "Expected: root folder, relative album path, file paths..."

	set rootFolderName to item 1 of argv
	set relativePath to item 2 of argv
	set filePathArgs to items 3 thru -1 of argv

	-- Build file references OUTSIDE tell block (POSIX file = Standard Addition)
	set mediaFiles to {}
	repeat with filePath in filePathArgs
		set end of mediaFiles to (POSIX file (contents of filePath))
	end repeat

	tell application "Photos"
		activate
		set rootFolder to my ensureTopLevelFolder(rootFolderName)
		set targetAlbum to my ensureAlbumForPath(rootFolder, relativePath)

		-- Import referenced, skip duplicates as safety net
		«event IPXSimpo» mediaFiles given «class toAl»:targetAlbum, «class skDU»:true
	end tell
end run

on ensureAlbumForPath(rootFolder, relativePath)
	set pathParts to my splitText(relativePath, "/")

	tell application "Photos"
		set parentFolder to rootFolder

		if (count of pathParts) is 0 then
			return my ensureAlbum("_Racine", parentFolder)
		end if

		if (count of pathParts) is 1 then
			return my ensureAlbum(item 1 of pathParts, parentFolder)
		end if

		repeat with i from 1 to ((count of pathParts) - 1)
			set parentFolder to my ensureChildFolder(item i of pathParts, parentFolder)
		end repeat

		return my ensureAlbum(item -1 of pathParts, parentFolder)
	end tell
end ensureAlbumForPath

on ensureTopLevelFolder(folderName)
	tell application "Photos"
		repeat with candidateContainer in containers
			if class of candidateContainer is folder and name of candidateContainer is folderName then return candidateContainer
		end repeat
		return make new folder named folderName
	end tell
end ensureTopLevelFolder

on ensureChildFolder(folderName, parentFolder)
	tell application "Photos"
		repeat with candidateContainer in containers of parentFolder
			if class of candidateContainer is folder and name of candidateContainer is folderName then return candidateContainer
		end repeat
		return make new folder named folderName at parentFolder
	end tell
end ensureChildFolder

on ensureAlbum(albumName, parentFolder)
	tell application "Photos"
		repeat with candidateContainer in containers of parentFolder
			if class of candidateContainer is album and name of candidateContainer is albumName then return candidateContainer
		end repeat
		return make new album named albumName at parentFolder
	end tell
end ensureAlbum

on splitText(sourceText, delimiter)
	if sourceText is "" then return {}
	set oldDelimiters to AppleScript's text item delimiters
	set AppleScript's text item delimiters to delimiter
	set textItems to text items of sourceText
	set AppleScript's text item delimiters to oldDelimiters
	return textItems
end splitText
APPLESCRIPT
fi

import_chunk() {
  local rel_path="$1"
  shift

  if (( RUN )) && [[ -n "$APPLESCRIPT_HELPER" ]]; then
    if osascript "$APPLESCRIPT_HELPER" "$ROOT_FOLDER" "$rel_path" "$@"; then
      # Success — record fingerprints in manifest
      for file in "$@"; do
        fingerprint "$file" >> "$MANIFEST"
      done
      return 0
    else
      print -u2 "  ⚠ Import failed for some files in $rel_path"
      return 1
    fi
  fi
}

# --- Main loop ---
while IFS= read -r -d '' dir; do
  all_files=()
  while IFS= read -r -d '' file; do
    all_files+=("$file")
  done < <(find "$dir" -maxdepth 1 -type f \( "${is_media_expr[@]}" \) -print0)

  if (( ${#all_files[@]} == 0 )); then
    continue
  fi

  rel_path="${dir#$SOURCE_DIR}"
  rel_path="${rel_path#/}"
  # POSIX ":" in folder names = "/" in Finder/HFS
  rel_path="${rel_path//:///}"
  while [[ "$rel_path" == *"//"* ]]; do rel_path="${rel_path//\/\///}"; done
  [[ -z "$rel_path" ]] && rel_path="_Racine"

  # Filter out already-imported files (by fingerprint)
  new_files=()
  skipped=0
  for file in "${all_files[@]}"; do
    fp=$(fingerprint "$file")
    if (( ${+imported[$fp]} )); then
      (( skipped += 1 )) || true
    else
      new_files+=("$file")
    fi
  done

  (( total_skipped += skipped )) || true
  (( total_dirs += 1 )) || true

  if (( ${#new_files[@]} == 0 )); then
    print -- "  ✓ $ROOT_FOLDER/$rel_path (${#all_files[@]} fichiers, tous déjà importés)"
    continue
  fi

  (( total_new += ${#new_files[@]} )) || true

  if (( skipped > 0 )); then
    print -- "-> $ROOT_FOLDER/$rel_path (${#new_files[@]} nouveaux, $skipped déjà importés)"
  else
    print -- "-> $ROOT_FOLDER/$rel_path (${#new_files[@]} fichiers)"
  fi

  if (( RUN )); then
    chunk=()
    for file in "${new_files[@]}"; do
      chunk+=("$file")
      if (( ${#chunk[@]} >= CHUNK_SIZE )); then
        import_chunk "$rel_path" "${chunk[@]}" > /dev/null
        chunk=()
      fi
    done
    if (( ${#chunk[@]} > 0 )); then
      import_chunk "$rel_path" "${chunk[@]}" > /dev/null
    fi
  fi
done < <(find "$SOURCE_DIR" -type d -print0)

# Cleanup temp file
[[ -n "$APPLESCRIPT_HELPER" ]] && rm -f "$APPLESCRIPT_HELPER"

print ""
print "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
print "Dossiers scannés:  $total_dirs"
print "Nouveaux fichiers: $total_new"
print "Déjà importés:     $total_skipped"

if (( RUN )); then
  if (( total_new > 0 )); then
    print "✓ Import terminé."
  else
    print "✓ Rien de nouveau à importer."
  fi
else
  if (( total_new > 0 )); then
    print "Relance avec --run pour importer les $total_new nouveaux fichiers."
  else
    print "✓ Tout est déjà synchronisé."
  fi
fi
