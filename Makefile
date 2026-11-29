PREFIX ?= /usr/local

.PHONY: lint test check install

lint:
	shellcheck -s sh vw-exec test/stub/bw scripts/install-ci-tools.sh scripts/live-check.sh
	shellcheck -s bash test/*.bats

test:
	bats test/

check: lint test

install:
	install -d "$(DESTDIR)$(PREFIX)/bin"
	install -m 0755 vw-exec "$(DESTDIR)$(PREFIX)/bin/vw-exec"
