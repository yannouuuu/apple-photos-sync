#!/bin/zsh
set -euo pipefail

INSTALL_DIR="${HOME}/.local/bin"
SCRIPT_NAME="sync-photos"
SOURCE="sync-photos.zsh"

if [[ ! -f "$SOURCE" ]]; then
  print -u2 "Error: $SOURCE not found. Run this from the repo directory."
  exit 1
fi

mkdir -p "$INSTALL_DIR"
cp "$SOURCE" "${INSTALL_DIR}/${SCRIPT_NAME}"
chmod +x "${INSTALL_DIR}/${SCRIPT_NAME}"

print "✓ Installed to ${INSTALL_DIR}/${SCRIPT_NAME}"
print ""
print "Make sure ~/.local/bin is in your PATH:"
print "  export PATH=\"\$HOME/.local/bin:\$PATH\""
print ""
print "Optional aliases for ~/.zshrc:"
print "  alias photosync=\"sync-photos --dry-run\""
print "  alias photosync-run=\"sync-photos --run\""
print ""
print "Usage:"
print "  sync-photos            # dry run (preview)"
print "  sync-photos --run      # import into Photos.app"
