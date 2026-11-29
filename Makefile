.PHONY: lint test check

lint:
	shellcheck -s sh vw-exec test/stub/bw scripts/install-ci-tools.sh
	shellcheck -s bash test/vw-exec.bats

test:
	bats test/

check: lint test
