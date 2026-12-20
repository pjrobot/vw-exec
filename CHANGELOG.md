# Changelog

## 0.1.1 (unreleased)

- The Hermes example skill is now called `vw-exec` (was `vaultwarden`), in
  `examples/hermes/skills/vw-exec/`, so it doesn't clash with the `vaultwarden` plugin in the
  Hermes plugin catalog. The Hermes README shows how to install it with `hermes skills install`.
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
