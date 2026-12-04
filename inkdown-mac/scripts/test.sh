#!/usr/bin/env bash
# Runs the whole test suite in bounded batches.
#
# On a Mac with only the Command Line Tools, swift-testing's runner can exit
# before a large parallel batch finishes: `swift test` prints no summary and
# returns 0 while some tests are still starting. Twenty tests per invocation
# always complete and report a real exit status. With Xcode installed the
# batches simply run in sequence.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

bash scripts/build-backend.sh || exit 1

scratch=$(mktemp -d "${TMPDIR:-/tmp}/inkdown-tests.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

swift test list > "$scratch/list.log" 2>&1
if [ $? -ne 0 ]; then
    echo "Could not list tests:"
    cat "$scratch/list.log"
    exit 1
fi

grep -E '^InkdownCoreTests\.[^/]+/[A-Za-z]' "$scratch/list.log" \
    | sed -E 's|.*/||; s|\(\)$||' \
    | sort -u > "$scratch/names.txt"

total=$(wc -l < "$scratch/names.txt" | tr -d ' ')
if [ "$total" -eq 0 ]; then
    echo "No tests found."
    exit 1
fi
echo "Running $total tests in batches of 20…"

split -l 20 "$scratch/names.txt" "$scratch/batch-"
failed=0
ran=0
for batch in "$scratch"/batch-*; do
    ran=$((ran + 1))
    filter=$(paste -sd'|' "$batch")
    log="$scratch/run-$ran.log"
    swift test --filter "$filter" > "$log" 2>&1
    status=$?
    if [ $status -ne 0 ] || ! grep -q 'Test run with' "$log"; then
        failed=1
        mkdir -p build
        cp "$log" "build/test-failure-$ran.log"
        echo "Batch $ran FAILED (status $status); log: build/test-failure-$ran.log"
        grep -aE '✘|error:|Expectation failed' "$log" | head -20
    else
        echo "Batch $ran/$(ls "$scratch"/batch-* | wc -l | tr -d ' ') passed"
    fi
done

if [ "$failed" -ne 0 ]; then
    echo "Test suite failed."
    exit 1
fi
echo "All $total tests passed."
