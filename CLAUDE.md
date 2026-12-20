# vw-exec

One POSIX `sh` script, `vw-exec`, that injects Vaultwarden secrets into a child command's
environment. This file is for anyone (person or agent) changing it.

## Commands

```sh
mise run lint    # shellcheck
mise run test    # bats test/
mise run check   # both
mise run install # to $PREFIX/bin, default /usr/local
```

The tasks are plain POSIX `sh` scripts in `mise-tasks/`. CI runs them directly, and so can
anyone without mise (`mise-tasks/check`).

Locally you need shellcheck and bats on `PATH`. CI installs pinned versions of both, plus
TruffleHog, with `scripts/install-ci-tools.sh`. The Forgejo workflow (`.forgejo/`) and the GitHub
mirror's (`.github/`) both run it, and their steps must stay the same. Only the checkout action
differs: each forge has its own (`data.forgejo.org/actions/checkout`, `actions/checkout`),
versioned separately.

## Releasing

1. Set `_vw_version` in `vw-exec`, and turn `(unreleased)` in `CHANGELOG.md` into the date.
2. Merge, then tag the merge commit `v<version>` on Forgejo and push the tag.
3. The push mirror carries the tag to GitHub, where `.github/workflows/release.yml` checks that
   the tag matches `vw-exec --version`, runs `mise-tasks/check`, and publishes the script with its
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

## Hermes plugin (`plugin/`)

A Hermes Agent plugin, installed as `pjrobot/vw-exec/plugin` and, once listed, from the Hermes
plugin catalog with `subdir: plugin`. It is Python run by Hermes, not part of the script, so the
POSIX-sh invariant above doesn't apply to it. `test/plugin.bats` checks it without Python.

- **`plugin/` must stay self-contained.** Hermes installs and scans that directory alone, so
  nothing in it may point at `../`, and the install scanner reads all of it. Don't name
  `printenv` in it: the skill scan blocks the bare word even inside a prohibition.
- **`plugin/README.md` is the Hermes Marketplace page.** Link to the rest of the repo by
  absolute GitHub URL. Its "What it can reach" section is the plugin's disclosure: change it
  when the plugin's behaviour changes.
- **`register()` must pass the capability probe** that `hermes plugins validate` and
  plugin-catalog CI run, which passes a stand-in context with only the public `register_*` and
  `get_config` surface. Don't read undocumented context attributes such as `ctx.manifest`.
- **`plugin/prompt.md` is in every session's prompt**, so it stays one short paragraph, under
  `_MAX_CHARS` (2000): Hermes drops an oversized section entirely. HTML comments are stripped.
  It says what never to do; the skill says how.
- **The skill's directory name is its name** (`vw-exec`, namespaced `vw-exec:vw-exec`), and
  `prompt.md` refers to it. It must also work installed alone, unnamespaced.
- **`version` in `plugin.yaml` equals the newest changelog version**, released or not, and
  `requires_hermes` stays at the first release with `register_system_prompt_section` (0.21.6).

## Gotchas

- `test/stub/bw` models only what vw-exec relies on. A new `bw` call needs the stub taught
  about it first, or the test fails with "unsupported command".
- In bats, a bare `! cmd` never fails a test; use `run ! cmd`. shellcheck (SC2314) catches it.
- Item names are carried between the two loops as newline-separated lines under `set -f`.
  That is why names may not contain a newline, and why a name like `*` isn't globbed.
- **The repo is public**, and the GitHub copy is a mirror of a self-hosted Forgejo. Nothing in it
  may refer to private infrastructure: not in files, and not in commit messages either.
