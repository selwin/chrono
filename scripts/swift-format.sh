#!/bin/zsh
# Formats the files prek passes in, like `make format`.
set -eu

# As in the Makefile: Xcode may be installed without being the active toolchain.
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

exec xcrun swift-format format --in-place --parallel "$@"
