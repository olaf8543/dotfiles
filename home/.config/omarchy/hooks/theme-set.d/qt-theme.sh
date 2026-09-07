#!/bin/bash
# Retint Qt applications (Strawberry, kdenlive, ...) to the theme just applied.
#
# The generator pokes the file qt6ct watches, and the qt6ct style is Fusion, so
# running Qt apps pick up the new palette on their own within a few seconds.
# Strawberry's own [Appearance] keys -- the tab strip color and the
# playing-song color -- are read once at startup, so those need a restart.

set -euo pipefail
exec "$HOME/.local/bin/omarchy-qt-theme"
