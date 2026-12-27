GO122 ?= $(HOME)/sdk/go1.22.12/bin
ifneq ($(wildcard $(GO122)/go),)
export PATH := $(GO122):$(PATH)
endif

PREFIX ?= $(HOME)/.local
DESTDIR ?=

.DEFAULT_GOAL := minigo

.PHONY: minigo test-minigo all core stdlib install uninstall install-system uninstall-system test test-stdlib test-install check clean bench
all: core stdlib

# The course entry point only needs the native compiler and embedded runtime.
ifeq ($(OS),Windows_NT)
minigo test-minigo clean:
	python -X utf8 scripts/windows.py $@
else
minigo:
	dune build bin/minigo.exe
	install -m 755 _build/default/bin/minigo.exe minigo.tmp
	mv -f minigo.tmp minigo

test-minigo: minigo
	python3 integration/minigo_cli.py ./minigo

clean:
	dune clean
	rm -f minigo minigo.tmp gocaml _stdlib/libgocamlstd.a _stdlib/catalog.tsv _stdlib/catalog-cgo.tsv _stdlib/exports.go _stdlib/bridge.go _stdlib/libgocamlstd.tmp.h
endif

core:
	dune build bin/main.exe
	install -m 755 _build/default/bin/main.exe gocaml.tmp
	mv -f gocaml.tmp gocaml

stdlib: _stdlib/catalog.tsv _stdlib/catalog-cgo.tsv _stdlib/libgocamlstd.a

_stdlib/catalog.tsv _stdlib/catalog-cgo.tsv _stdlib/libgocamlstd.a &: stdlib/generate.go stdlib/bridge.go
	@go version | grep -q 'go1.22.12 linux/amd64' || { echo 'Standard library requires Linux Go 1.22.12 (or make core)'; exit 1; }
	mkdir -p _stdlib
	GOENV=off GOFLAGS= GOWORK=off GOTOOLCHAIN=local go run stdlib/generate.go _stdlib
	cp stdlib/bridge.go _stdlib/bridge.go
	cd _stdlib && GOENV=off GOFLAGS= GOWORK=off GOTOOLCHAIN=local CGO_ENABLED=1 go build -trimpath -buildmode=c-archive -ldflags='-s -w' -o libgocamlstd.tmp.a bridge.go exports.go
	mv -f _stdlib/libgocamlstd.tmp.a _stdlib/libgocamlstd.a

install install-system: all

install uninstall:
	sh scripts/install.sh $@ "$(PREFIX)" "$(DESTDIR)"

# Compile as the caller. Only copying to a protected prefix requires sudo.
install-system uninstall-system: PREFIX = /usr/local
install-system uninstall-system:
	@elevate=; if [ -z "$(DESTDIR)" ] && [ "$$(id -u)" != 0 ]; then elevate=sudo; fi; \
	$$elevate sh scripts/install.sh $(@:-system=) "$(PREFIX)" "$(DESTDIR)"

test-install: all
	python3 integration/install.py

test-stdlib: all
	sh tests_frontend/sdk.sh
	python3 integration/stdlib_cli.py
	python3 integration/stdlib_features.py
	python3 integration/source_packages.py
	python3 tests/stdlib_examples.py --json _build/stdlib-examples.json
	python3 tests_backend/bridge/run.py
	python3 tests_backend/bridge/live.py --sanitize-generated
	python3 tests/stdlib.py --link-imports --json _build/stdlib-api.json
	python3 tests/stdlib_survey.py --api-report _build/stdlib-api.json --json _build/stdlib-survey.json
	python3 tests/stdlib_report.py

check: all
	$(MAKE) test-minigo
	dune runtest
	python3 integration/cli.py
	sh tests_frontend/differential.sh
	python3 tests/verify.py --suite compile
	python3 tests/verify.py --suite core --suite official --suite challenge --suite semantic --suite named --suite range --suite slices --suite structs --suite methods --fuzz 12 --slice-fuzz 6

test: check
	python3 tests_backend/check.py --sanitize-generated

bench: all
	python3 bench/run.py --repeats 3 --jobs 2
