set shell := ["zsh", "-cu"]

default:
    @just --list

# Remove generated Xcode products, indexes, and Swift package caches.
clean:
    for attempt in {1..3}; do rm -rf .build && break; sleep 1; done
    test ! -e .build

generate:
    xcodegen generate

# Pre-resolve SwiftPM packages with visible progress and timing.
resolve-packages: generate
    ../../tools/apple-app.sh resolve-packages "$PWD" Quran Quran com.productivitysuite.quran.ios

build-macos: generate
    GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=http.version GIT_CONFIG_VALUE_0=HTTP/1.1 GIT_CONFIG_KEY_1=http.postBuffer GIT_CONFIG_VALUE_1=524288000 xcodebuild -verbose -project Quran.xcodeproj -scheme Quran -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode build CODE_SIGNING_ALLOWED=NO

test-macos: generate
    GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=http.version GIT_CONFIG_VALUE_0=HTTP/1.1 GIT_CONFIG_KEY_1=http.postBuffer GIT_CONFIG_VALUE_1=524288000 xcodebuild -verbose -project Quran.xcodeproj -scheme Quran -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode test CODE_SIGNING_ALLOWED=NO

build-macos-signed: generate
    GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=http.version GIT_CONFIG_VALUE_0=HTTP/1.1 GIT_CONFIG_KEY_1=http.postBuffer GIT_CONFIG_VALUE_1=524288000 xcodebuild -verbose -project Quran.xcodeproj -scheme Quran -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode build

run-macos: build-macos-signed
    ../../tools/apple-app.sh run-macos "$PWD" Quran com.productivitysuite.quran

install-macos: release-macos
    ../../tools/apple-app.sh install-macos "$PWD" Quran com.productivitysuite.quran

release-macos: generate
    GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=http.version GIT_CONFIG_VALUE_0=HTTP/1.1 GIT_CONFIG_KEY_1=http.postBuffer GIT_CONFIG_VALUE_1=524288000 xcodebuild -verbose -project Quran.xcodeproj -scheme Quran -configuration Release -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode build

# Boot and open Simulator.app without building (override with IOS_SIMULATOR_NAME).
setup-sim: generate
    ../../tools/apple-app.sh setup-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

# List available iPhone simulators.
sim-list:
    @xcrun simctl list devices available | grep iPhone

# Build the iOS app for Simulator (boots and opens Simulator.app first).
build-sim: generate
    ../../tools/apple-app.sh build-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

# Run iOS unit/UI tests on Simulator.
test-sim: generate
    ../../tools/apple-app.sh test-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

# Build, install, and launch QuranIOS in Simulator (opens Simulator.app).
run-sim: generate
    ../../tools/apple-app.sh run-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

# Alias for `just run-sim`.
sim: run-sim

build-device: generate
    ../../tools/apple-app.sh build-device "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

install-ios: generate
    ../../tools/apple-app.sh install-device "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

run-device: generate
    ../../tools/apple-app.sh run-device "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

update-icon picture:
    #!/usr/bin/env bash
    set -euo pipefail

    project_directory="{{justfile_directory()}}"
    "$project_directory/../../tools/update-apple-app-icon.sh" \
        "$project_directory" Quran "{{picture}}"

build target="macos":
    @case "{{target}}" in macos) just build-macos ;; ios) just build-device ;; *) echo "target must be macos or ios" >&2; exit 2 ;; esac

test target="macos":
    @case "{{target}}" in macos) just test-macos ;; ios) just test-sim ;; *) echo "target must be macos or ios" >&2; exit 2 ;; esac

run target="macos":
    @case "{{target}}" in macos) just run-macos ;; ios) just run-device ;; *) echo "target must be macos or ios" >&2; exit 2 ;; esac

install target="macos":
    @case "{{target}}" in macos) just install-macos ;; ios) just install-ios ;; *) echo "target must be macos or ios" >&2; exit 2 ;; esac

release: release-macos
