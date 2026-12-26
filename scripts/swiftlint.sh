#!/bin/zsh
# Lints the files prek passes in, like `make lint`.
set -eu

# As in the Makefile. SwiftLint loads sourcekitd from here; the Command Line Tools don't ship it.
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

if ! command -v swiftlint >/dev/null; then
    print -u2 "swiftlint not found: brew install swiftlint"
    exit 1
fi

# --force-exclude applies .swiftlint.yml's exclusions to explicitly passed paths too.
exec swiftlint lint --strict --quiet --force-exclude "$@"
