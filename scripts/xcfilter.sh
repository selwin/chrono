#!/bin/zsh
# Keeps xcodebuild output readable: our errors and warnings, test results and the final status.
grep -E --line-buffered 'error: |warning: |recorded an issue|Test run with|\*\* ' | grep -vE --line-buffered 'xcodebuild\[|xctest\[|appintentsmetadataprocessor|CoreDevice|CoreSimulator' || true
