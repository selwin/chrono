#!/bin/zsh
# Reports format and lint problems in Swift files that are modified or untracked but not
# staged. prek stashes unstaged changes while its hooks run, so `make hooks` links this in
# as a plain git post-commit hook. It modifies nothing and can't block the commit.
set -eu

# As in the Makefile: Xcode may be installed without being the active toolchain.
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

cd "$(git rev-parse --show-toplevel)"

# NUL-separated, so paths with spaces survive; -f skips files deleted in the working tree.
files=()
for file in ${(0)"$(git ls-files -z --modified --others --exclude-standard -- Shared Mac chronoTests)"}; do
    [[ $file == *.swift && -f $file ]] && files+=($file)
done
(( ${#files} )) || exit 0

print -- "Checking unstaged Swift files (report only; the commit is unaffected):"
failed=0
xcrun swift-format lint --strict --parallel $files || failed=1
scripts/swiftlint.sh $files || failed=1
exit $failed
