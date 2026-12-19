#!/bin/sh
# Xcode build phase: copies what the app needs from Vendor/ into the app bundle.
set -eu
FREE="$SRCROOT/Vendor/exercise-dataset"
PREVIEW="$SRCROOT/Vendor/repdb-preview"
DEST="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"

if [ ! -f "$FREE/exercises.json" ] || [ ! -d "$FREE/images/flat" ]; then
  echo "error: Exercise data is missing from Vendor/. Run scripts/fetch-data.sh, then build again."
  exit 1
fi

# Only the JSON and the flat stills. premium-samples/ must never ship.
mkdir -p "$DEST/RepDB"
rsync -a "$FREE/exercises.json" "$DEST/RepDB/"
rsync -a --delete "$FREE/images/flat" "$DEST/RepDB/"

# The preview pack is development-only art, so it goes into Debug builds and nowhere else.
if [ "$CONFIGURATION" = "Debug" ] && [ -d "$PREVIEW/images" ]; then
  mkdir -p "$DEST/PreviewArt"
  rsync -a --delete "$PREVIEW/images/classic" "$PREVIEW/images/animations" "$PREVIEW/images/muscle_heatmap" "$DEST/PreviewArt/"
else
  rm -rf "$DEST/PreviewArt"
fi
