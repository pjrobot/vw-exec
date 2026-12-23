# Changelog

## 0.2.2 (2026-12-23)

Load on a normal Hermes install.

- The plugin imported `yaml`, but Hermes doesn't bundle PyYAML, so the plugin failed to
  load. It now imports `safe_load` from Hermes' own `hermes_yaml` module. File reads pass
  `encoding="utf-8"` explicitly. The script is unchanged apart from its version.

## 0.2.1 (2026-12-21)

The Hermes plugin's wording. The script is unchanged apart from its version.

- The prompt section and the skill now forbid `bw get`, `bw list` and `bw export` "directly or
  through a wrapper script". A sandbox with its own wrapper over `bw` (one that logs in and then
  runs `bw get` for you) was otherwise not covered by the rule. The skill also says that
  `list items` prints passwords, and to ask the user for an item's name rather than search.

## 0.2.0 (2026-12-20)

The Hermes plugin. The script is unchanged apart from its version.

- A Hermes plugin, in `plugin/`: `hermes plugins install pjrobot/vw-exec/plugin --enable`. It
  adds an always-on prompt section that forbids printing a secret or the sandbox's environment
  in any session, and bundles the skill as `vw-exec:vw-exec`. It makes no network calls, runs
  no commands and reads no credentials itself.
- The Hermes skill is now called `vw-exec` (was `vaultwarden`), so it doesn't clash with the
  `vaultwarden` plugin in the Hermes plugin catalog, and it lives in `plugin/skills/vw-exec/`.
  It can still be installed alone with `hermes skills install`.
- The skill no longer names `printenv` in its list of commands never to run. Hermes' skill
  security scan blocked any community skill containing the word, even in a prohibition, so
  `hermes skills install` refused it. "Never print the environment" still covers it.

## 0.1.0 (2026-11-29)

The first release.

- `vw-exec -e NAME=ITEM ... -- command` reads each item's password with `bw`, exports it to the
  command, and runs the command with `exec`. No value reaches vw-exec's own output, a process
  argument or a file.
- Unattended login and unlock from `BW_CLIENTID`, `BW_CLIENTSECRET` and `BW_PASSWORD`, with the
  session key cached between runs, and a `bw sync` before every read.
- A lock serialises logins and unlocks across concurrent runs.
- A complete setup for Hermes Agent in `examples/hermes/`.
- `scripts/live-check.sh`, to check vw-exec against your own vault.
