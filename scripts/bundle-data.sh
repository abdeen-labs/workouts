#!/bin/sh
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
#
# Xcode build phase: copies what the app needs from Vendor/ and MuscleHeatmap/ into the app bundle.
set -eu
FREE="$SRCROOT/Vendor/exercise-dataset"
PREVIEW="$SRCROOT/Vendor/repdb-preview"
HEATMAP="$SRCROOT/MuscleHeatmap"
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
  rsync -a --delete "$PREVIEW/images/classic" "$PREVIEW/images/animations" "$DEST/PreviewArt/"
else
  rm -rf "$DEST/PreviewArt"
fi

# Copied as a folder: the same file names exist for both figures and both sides.
rsync -a --delete "$HEATMAP" "$DEST/"

# The app shows these licenses from the same files the repository carries.
cp "$SRCROOT/LICENSE" "$DEST/License Workouts.txt"
cp "$HEATMAP/LICENSE" "$DEST/License Muscle heatmap.txt"
