#!/bin/sh
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
#
# Puts the exercise data into the git-ignored Vendor/ folder.
#
#   scripts/fetch-data.sh                          the free dataset (required)
#   scripts/fetch-data.sh path/to/repdb-preview.zip  also the preview art (optional,
#                                                  bundled into Debug builds only)
set -eu
cd "$(dirname "$0")/.."
mkdir -p Vendor

if [ -d Vendor/exercise-dataset/.git ]; then
  echo "Updating Vendor/exercise-dataset"
  git -C Vendor/exercise-dataset pull --ff-only --quiet
else
  echo "Cloning the free RepDB dataset into Vendor/exercise-dataset"
  git clone --quiet --depth 1 https://github.com/RepDB/exercise-dataset Vendor/exercise-dataset
fi

if [ "${1:-}" ]; then
  echo "Unpacking $1 into Vendor/repdb-preview"
  rm -rf Vendor/repdb-preview
  mkdir -p Vendor/repdb-preview
  unzip -q "$1" 'images/*' 'LICENSE.md' 'README.md' -d Vendor/repdb-preview
fi

echo "Done. Exercise data by RepDB (repdb.co)"
