#!/bin/sh
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
#
# Builds the app for the simulator and runs the unit tests.
cd "$(dirname "$0")/.."
xcodebuild -project Workouts.xcodeproj -scheme Workouts -destination "platform=iOS Simulator,name=${SIMULATOR:-iPhone 18 Pro}" \
  -derivedDataPath build -skipMacroValidation test > build-test.log 2>&1
status=$?
grep -E "error:|warning: |✘|Test run with|recorded an issue" build-test.log | grep -v -e 'appintentsmetadataprocessor' -e '^ *|' | sort -u | head -60
exit $status
