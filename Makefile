GO122 ?= $(HOME)/sdk/go1.22.12/bin
ifneq ($(wildcard $(GO122)/go),)
export PATH := $(GO122):$(PATH)
endif

.PHONY: all test check clean bench
all:
	dune build bin/main.exe
	install -m 755 _build/default/bin/main.exe gocaml.tmp
	mv -f gocaml.tmp gocaml

check: all
	dune runtest
	python3 integration/cli.py
	sh tests_frontend/differential.sh
	python3 tests/verify.py --suite compile
	python3 tests/verify.py --suite core --suite official --suite challenge --suite semantic --suite named --suite range --suite slices --suite structs --suite methods --fuzz 12 --slice-fuzz 6

test: check
	python3 tests_backend/check.py --sanitize-generated

bench: all
	python3 bench/run.py --repeats 3 --jobs 2

clean:
	dune clean
	rm -f gocaml
