# ApplePhotosSync

Sync a folder structure into Apple Photos as referenced albums — no iCloud, no duplication, just organized.

## What it does

Takes a directory tree like:

```
~/Pictures/Photos/
├── 2026/
│   ├── Vacances Italie/
│   ├── Soirées/
│   └── Concerts/
├── Par Personnes/
│   ├── Alice/
│   └── Bob/
└── Photos de Profil/
```

And mirrors it in Photos.app:

```
Photos (folder)
├── 2026 (folder)
│   ├── Vacances Italie   ← album
│   ├── Soirées           ← album
│   └── Concerts          ← album
├── Par Personnes (folder)
│   ├── Alice             ← album
│   └── Bob               ← album
└── Photos de Profil      ← album
```

**Key features:**
- **Referenced mode** — files stay on disk, not copied into the Photos library
- **Idempotent** — safe to re-run, skips existing albums, Photos handles duplicates
- **Incremental** — add new folders/photos, re-run, only new content is imported
- **HFS-aware** — handles macOS `:` ↔ `/` character mapping in folder names

## Installation

```bash
# Clone
git clone https://github.com/YOUR_USERNAME/ApplePhotosSync.git
cd ApplePhotosSync

# Install
./install.sh
```

Or manually:

```bash
cp sync-photos.zsh ~/.local/bin/sync-photos
chmod +x ~/.local/bin/sync-photos
```

## Usage

```bash
# Preview what will be imported (dry run)
sync-photos

# Actually import into Photos.app
sync-photos --run

# Custom source folder and root name
sync-photos --source "/path/to/my/photos" --root "MyPhotos" --run
```

### Recommended aliases (add to `~/.zshrc`):

```bash
alias photosync="sync-photos --dry-run"
alias photosync-run="sync-photos --run"
```

## Workflow

1. Organize your photos in `~/Pictures/Photos/` using regular Finder folders
2. Run `sync-photos` to preview
3. Run `sync-photos --run` to import
4. When you add new photos or folders, just run again — it's incremental

## Configuration

| Flag | Default | Description |
|------|---------|-------------|
| `--source PATH` | `~/Pictures/Photos` | Root folder to scan |
| `--root NAME` | `Photos` | Name of the top-level folder in Photos.app |
| `--run` | off | Actually perform the import (default is dry run) |
| `--dry-run` | on | Preview mode, no changes |

## Supported formats

**Images:** JPG, JPEG, PNG, HEIC, HEIF, TIF, TIFF, GIF, DNG, RAW, CR2, NEF, ARW, RW2

**Video:** MOV, MP4, M4V, AVI, MTS, M2TS, 3GP

## How it works

1. Walks the source directory tree with `find`
2. For each folder containing media files, computes the relative path
3. Generates an inline AppleScript that:
   - Creates the folder/album hierarchy in Photos.app (if needed)
   - Imports files in chunks of 150 with `skip duplicates` enabled
4. Uses the private `«event IPXSimpo»` Apple Event for referenced import (no copy)

## Requirements

- macOS (tested on Sequoia 15.x)
- Zsh (default shell on macOS)
- Photos.app

## License

MIT
