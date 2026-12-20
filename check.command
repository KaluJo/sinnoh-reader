#!/bin/zsh
set -eu
cd "${0:A:h}"
out="$(mktemp -d -t sinnoh-checks)"
trap 'rm -rf "$out"' EXIT

run_checks() {
    local check_name="$1"
    shift
    swiftc -parse-as-library -swift-version 5 "$@" "Tests/${check_name}Checks.swift" -o "$out/$check_name"
    "$out/$check_name"
}
run_checks Language Sources/Studio/StudioLanguages.swift
run_checks Phrase Sources/Studio/StudioLanguages.swift Sources/Studio/StudioPhrases.swift
run_checks Provider Sources/Studio/StudioProviders.swift
run_checks Realtime Sources/Studio/StudioRealtime.swift
run_checks Feed Sources/Studio/StudioFeed.swift
run_checks Capture Sources/Studio/StudioProviders.swift Sources/Studio/StudioCapture.swift
run_checks Prediction Sources/Studio/StudioPrediction.swift
python3 -B Tests/index_game_test.py
python3 -B Tests/feed_privacy_test.py
python3 -B Tests/release_check.py
run_checks LookAhead Sources/Studio/*.swift
run_checks Session Sources/Studio/*.swift
run_checks Play Sources/Studio/*.swift
run_checks Speaking Sources/Studio/*.swift
run_checks Game Sources/Studio/*.swift
