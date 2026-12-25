#!/bin/sh
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
#
# Draws the trophies into Workouts/Resources/Trophies, each statue in every material.
#
#   scripts/trophies/draw.sh              all of them
#   scripts/trophies/draw.sh bench squat  only these
#
# Set PYTHON to a Python that has what requirements.txt lists. A sheet to look at ends up in build/trophies/sheet.png.
set -eu
cd "$(dirname "$0")"
PYTHON="${PYTHON:-python3}"
[ $# -gt 0 ] || set -- $("$PYTHON" statues.py --names)
printf '%s\n' "$@" | xargs -P 4 -n 1 "$PYTHON" statues.py > /dev/null
"$PYTHON" paint.py "$@"
