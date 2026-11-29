# vw-exec

One POSIX `sh` script, `vw-exec`, that injects Vaultwarden secrets into a child command's
environment. This file is for anyone (person or agent) changing it.

## Commands

```sh
make lint    # shellcheck
make test    # bats test/
make check   # both
make install # to $(PREFIX)/bin, default /usr/local
```

Locally you need shellcheck and bats on `PATH`. CI installs pinned versions of both, plus
TruffleHog, with `scripts/install-ci-tools.sh`. The Forgejo workflow (`.forgejo/`) and the GitHub
mirror's (`.github/`) both run it, and their steps must stay the same. Only the checkout action
differs: each forge has its own (`data.forgejo.org/actions/checkout`, `actions/checkout`),
versioned separately.

## Releasing

1. Set `_vw_version` in `vw-exec`, and turn `(unreleased)` in `CHANGELOG.md` into the date.
2. Merge, then tag the merge commit `v<version>` on Forgejo and push the tag.
3. The push mirror carries the tag to GitHub, where `.github/workflows/release.yml` checks that
   the tag matches `vw-exec --version`, runs `make check`, and publishes the script with its
   `vw-exec.sha256`. That is what the README's install steps and the Hermes Dockerfile download.
4. Add a new `## <next> (unreleased)` section to the changelog.

## Invariants

- **No value ever reaches vw-exec's own stdout or stderr, argv, or a file.** That is the whole
  point of the tool. Every new path through the script needs a test that calls `refute_leak`.
- **bw's stderr is discarded, never relayed.** Its messages could carry part of a value.
  Errors name the item instead.
- **vw-exec's own variables all start with `_vw_`**, and `-e` refuses that prefix, so an
  injected name can't overwrite one. Nothing is exported until every item is read.
- **vw-exec ends by `exec`-ing the command**, so signals, stdin and the exit status are the
  command's own. Don't run the command as a background child of vw-exec: a non-interactive
  shell starts background jobs with INT and QUIT ignored, and POSIX sh can't undo that, so
  Ctrl-C would stop working. The summary line therefore comes before the command.
- **Login and unlock happen under the lock** (a symlink to `pid@host` in the cache directory),
  because concurrent logins and unlocks break each other.
- **Every `bw` call goes through `bwc`**, which adds `--nointeraction`. The stub fails any call
  without it.
- **Arguments are checked before `bw` is called.** The usage-errors test asserts that `bw`
  was never invoked.
- **POSIX sh, with `bw` and a shell as the only dependencies.** No bash, jq or python.
  `bw status` is parsed with sed.
- **The README's threat model and compatibility sections are part of the product.** Change
  them when the behaviour changes, and don't claim a `bw` or Vaultwarden version that hasn't
  actually been run.

## Gotchas

- `test/stub/bw` models only what vw-exec relies on. A new `bw` call needs the stub taught
  about it first, or the test fails with "unsupported command".
- In bats, a bare `! cmd` never fails a test; use `run ! cmd`. shellcheck (SC2314) catches it.
- Item names are carried between the two loops as newline-separated lines under `set -f`.
  That is why names may not contain a newline, and why a name like `*` isn't globbed.
- **The repo is public**, and the GitHub copy is a mirror of a self-hosted Forgejo. Nothing in it
  may refer to private infrastructure: not in files, and not in commit messages either.
