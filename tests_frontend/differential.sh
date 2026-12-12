#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/source.txt" "$tmp/expected.txt"; rmdir "$tmp"' EXIT
go run tests_frontend/scan_ref.go "$tmp/source.txt" > "$tmp/expected.txt"
dune exec tests_frontend/scan_compare.exe -- "$tmp/source.txt" < "$tmp/expected.txt"
