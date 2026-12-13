#!/bin/sh
# Verify a downloaded artifact against its pinned SHA-256.
# Usage: verify-artifact.sh <file> <expected-sha256>
# Exits non-zero on mismatch. There is intentionally no bypass.
set -eu

if [ "$#" -ne 2 ]; then
    echo "usage: $0 <file> <expected-sha256>" >&2
    exit 2
fi

file=$1
expected=$2

if [ ! -f "$file" ]; then
    echo "verify-artifact: no such file: $file" >&2
    exit 2
fi

actual=$(sha256sum "$file" | cut -d ' ' -f 1)

if [ "$actual" != "$expected" ]; then
    echo "verify-artifact: CHECKSUM MISMATCH for $file" >&2
    echo "  expected: $expected" >&2
    echo "  actual:   $actual" >&2
    exit 1
fi

echo "verify-artifact: OK $file ($actual)"