#!/bin/sh
# Independent SDK checks. The generated bindings are built without user input.
set -eu
cd "$(dirname "$0")/.."
export GOENV=off GOFLAGS= GOWORK=off GOTOOLCHAIN=local
test "$(go env GOVERSION)" = go1.22.12 || { echo "Go 1.22.12 required" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -f "$tmp/catalog.tsv" "$tmp/catalog-cgo.tsv" "$tmp/exports.go" "$tmp/sdk_test.go" "$tmp/bridge.go" "$tmp/check.a" "$tmp/check.h"; rmdir "$tmp"' EXIT
go run stdlib/generate.go "$tmp"
cp tests_frontend/sdk_test.go stdlib/bridge.go "$tmp"
cd "$tmp"
CGO_ENABLED=1 go test -count=1 -v exports.go sdk_test.go
CGO_ENABLED=1 go build -trimpath -buildmode=c-archive -ldflags='-s -w' -o check.a bridge.go exports.go
