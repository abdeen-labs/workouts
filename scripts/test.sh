#!/bin/sh
# Builds the app for the simulator and runs the unit tests.
cd "$(dirname "$0")/.."
xcodebuild -project Workouts.xcodeproj -scheme Workouts -destination "platform=iOS Simulator,name=${SIMULATOR:-iPhone 18 Pro}" \
  -derivedDataPath build test > build-test.log 2>&1
status=$?
grep -E "error:|warning: |✘|Test run with|recorded an issue" build-test.log | grep -v 'appintentsmetadataprocessor' | sort -u | head -60
exit $status
