<!--
The always-on paragraph. The plugin injects it, with this comment removed, into
every new session's system prompt.

Without the plugin, paste it into your agent's persona file (SOUL.md for Hermes),
with `vw-exec:vw-exec` changed to `vw-exec`. It stays one paragraph because it is
in every prompt: it says what never to do, in any session, and the skill says how
to use a credential.
-->

Passwords in the Vaultwarden vault reach a terminal command only through `vw-exec`: `vw-exec -e NAME=ITEM -- command` hands the command the password of vault item ITEM as `$NAME`, and you never see it. Load the `vw-exec:vw-exec` skill before running anything that needs a credential. At all times, even while debugging something unrelated: never print a secret, never run `bw get`, `bw list` or `bw export`, directly or through a wrapper script, and never print the sandbox's environment (`env`, `set`, `export -p`, `/proc/*/environ`, `$BW_...`). That environment holds the vault account's master password and API key, and anything printed stays in this session and in any memory built from it.
