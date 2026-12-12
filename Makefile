.PHONY: all test check clean bench
all:
	dune build bin/main.exe
	install -m 755 _build/default/bin/main.exe gocaml.tmp
	mv -f gocaml.tmp gocaml

check: all
	dune runtest
	python3 integration/cli.py
	sh tests_frontend/differential.sh
	python3 tests/verify.py --suite core --suite official --suite challenge --suite semantic --fuzz 12

test: check
	python3 tests_backend/check.py --sanitize-runtime

bench: all
	python3 bench/run.py --repeats 3 --jobs 2

clean:
	dune clean
	rm -f gocaml
