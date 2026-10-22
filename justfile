set shell := ["zsh", "-cu"]

default:
    @just --list

generate:
    xcodegen generate

build-macos: generate
    xcodebuild -project Quran.xcodeproj -scheme Quran -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode build CODE_SIGNING_ALLOWED=NO

test-macos: generate
    xcodebuild -project Quran.xcodeproj -scheme Quran -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode test CODE_SIGNING_ALLOWED=NO

run-macos: build-macos
    ../../tools/apple-app.sh run-macos "$PWD" Quran com.productivitysuite.quran

install-macos: release-macos
    ../../tools/apple-app.sh install-macos "$PWD" Quran com.productivitysuite.quran

release-macos: generate
    xcodebuild -project Quran.xcodeproj -scheme Quran -configuration Release -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/xcode build CODE_SIGNING_ALLOWED=NO

build-sim: generate
    ../../tools/apple-app.sh build-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

test-sim: generate
    ../../tools/apple-app.sh test-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

run-sim: generate
    ../../tools/apple-app.sh run-sim "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

build-device: generate
    ../../tools/apple-app.sh build-device "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

install-device: generate
    ../../tools/apple-app.sh install-device "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

run-device: generate
    ../../tools/apple-app.sh run-device "$PWD" Quran QuranIOS com.productivitysuite.quran.ios

update-icon picture:
    #!/usr/bin/env bash
    set -euo pipefail

    project_directory="{{justfile_directory()}}"
    "$project_directory/../../tools/update-apple-app-icon.sh" \
        "$project_directory" Review "{{picture}}"

build: build-macos
test: test-macos
run: run-macos
release: release-macos
