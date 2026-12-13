#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/CodexGlassTests.XXXXXXXX")"
swiftc -swift-version 5 Sources/TokenMeter.swift Tests/TokenMeterTests.swift -o "$tmp/token-tests"
"$tmp/token-tests"
swiftc -swift-version 5 Sources/Limits.swift Sources/Artwork.swift Tests/LimitTests.swift -o "$tmp/limit-tests"
"$tmp/limit-tests" "$@"
swiftc -swift-version 5 Sources/DesktopOverview.swift Tests/OverviewTests.swift -o "$tmp/overview-tests"
"$tmp/overview-tests"
swiftc -typecheck -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift
printf 'Swift type check passed\n'
