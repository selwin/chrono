SHELL := /bin/zsh
# Xcode may be installed without being the active toolchain, so point at it directly.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

PROJECT := chrono.xcodeproj
APP     := build/Build/Products/Debug/chrono.app
SOURCES := Shared Mac chronoTests
XCB     := xcodebuild -project $(PROJECT) -scheme chrono -derivedDataPath build -destination platform=macOS,arch=$(shell uname -m)

.PHONY: build run test format lint hooks hooks-all open

# macOS's make ignores .SHELLFLAGS, so without pipefail here a failure would exit 0.
build: $(PROJECT)
	set -o pipefail; $(XCB) build 2>&1 | scripts/xcfilter.sh

run: build
	scripts/run.sh $(APP)

test: $(PROJECT)
	set -o pipefail; $(XCB) test 2>&1 | scripts/xcfilter.sh

format:
	xcrun swift-format format --in-place --parallel --recursive $(SOURCES)

lint:
	swiftlint lint --strict --quiet

# An existing post-commit hook of another tool is kept, never overwritten.
hooks:
	prek install
	@hook="$$(git rev-parse --git-path hooks)/post-commit"; target="$(CURDIR)/scripts/check-unstaged.sh"; \
	if { [ -e "$$hook" ] || [ -L "$$hook" ]; } && [ "$$(readlink "$$hook")" != "$$target" ]; then \
		echo "Kept the existing $$hook; link it to $$target by hand to use it." >&2; \
	else ln -sf "$$target" "$$hook"; fi

hooks-all:
	prek run --all-files

open: $(PROJECT)
	open $(PROJECT)

# Every folder is listed so that adding or removing a file regenerates the project.
$(PROJECT): project.yml $(shell find $(SOURCES) -type d)
	xcodegen generate --quiet
	touch $(PROJECT)
