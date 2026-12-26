SHELL := /bin/zsh
.SHELLFLAGS := -o pipefail -c
# Xcode may be installed without being the active toolchain, so point at it directly.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

PROJECT := chrono.xcodeproj
APP     := build/Build/Products/Debug/chrono.app
XCB     := xcodebuild -project $(PROJECT) -scheme chrono -derivedDataPath build -destination platform=macOS,arch=$(shell uname -m)

.PHONY: build run test format open

build: $(PROJECT)
	$(XCB) build 2>&1 | scripts/xcfilter.sh

run: build
	scripts/run.sh $(APP)

test: $(PROJECT)
	$(XCB) test 2>&1 | scripts/xcfilter.sh

format:
	xcrun swift-format format --in-place --parallel --recursive Shared Mac chronoTests

open: $(PROJECT)
	open $(PROJECT)

# Directories are listed so that adding or removing a file regenerates the project.
$(PROJECT): project.yml Shared Mac chronoTests
	xcodegen generate --quiet
	touch $(PROJECT)
