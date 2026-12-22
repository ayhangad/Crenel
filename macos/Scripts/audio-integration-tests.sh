#!/bin/zsh

set -euo pipefail

cd "${0:A:h:h}"

readonly OPT_IN_SENTINEL="/tmp/Crenel.run-audio-integration-tests"

cleanup() {
  rm -f "$OPT_IN_SENTINEL"
}

trap cleanup EXIT INT TERM
touch "$OPT_IN_SENTINEL"

xcodebuild test \
  -project Crenel.xcodeproj \
  -scheme Crenel \
  -destination 'platform=macOS' \
  -only-testing:CrenelTests/MicrophoneCaptureIntegrationTests \
  -only-testing:CrenelTests/SystemAudioCaptureIntegrationTests \
  -only-testing:CrenelTests/DriveFeatureTests/testDictationWorksBesideTheLiveTranscript \
  -only-testing:CrenelTests/DriveFeatureTests/testSpeakerModelInstallsAndRuns
