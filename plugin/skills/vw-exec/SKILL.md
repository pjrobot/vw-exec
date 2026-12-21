---
name: vw-exec
description: "How to use a password from the Vaultwarden vault without it entering this conversation: run the command through vw-exec. Load before any task that needs a credential (a database password, an API token) that lives in the vault."
version: 1.2.0
---

# Using secrets from Vaultwarden

Everything a terminal command prints is saved in this session, and in any memory built from
it. A secret printed once stays there. So you never print a secret, and you never read one.
You hand it to the command that needs it.

## Use `vw-exec`

```sh
vw-exec -e PGPASSWORD="App database" -- pg_dump -h db -U app app > app.sql
```

`-e NAME=ITEM` reads the password of the vault item `ITEM` (its name or id) and gives it to
the command as `$NAME`. Only the command's own output comes back to you. Repeat `-e` for more
than one secret. Login and unlock happen automatically.

Never put a secret in a command's arguments: arguments show in `ps`. When a tool needs the
secret in a header or an option, pass it on stdin from inside `sh -c '...'`, with single
quotes so that the inner shell expands the variable and you never see the value. `printf` is
built into the shell, so it isn't a separate process:

```sh
vw-exec -e TOKEN="Deploy token" -- sh -c 'printf "Authorization: Bearer %s\n" "$TOKEN" | curl -fsS -H @- https://api.example.com/deploy'
```

## Don't

- **Don't run `bw get`, `bw list` or `bw export`, directly or through a wrapper script** that
  runs them for you. They print secrets: `list items` prints whole items, passwords included.
  To find an item's name, ask the user.
- **Never print the environment, anywhere in this sandbox**: no `env`, `set`,
  `export -p`, `cat /proc/*/environ`, or `echo $BW_...`. That applies even when you're
  debugging something unrelated. The sandbox's environment holds the vault account's master
  password and API key, which unlock everything shared with you.
- **Don't run anything under vw-exec that echoes its configuration**: `set -x`, verbose or debug
  flags, or a tool's "show config" command. vw-exec passes the command's output through
  unchanged.
- **Don't write a secret to a file** to use it later. Fetch it again with vw-exec when you
  need it.

## When something fails

- `could not read item 'X'`: the item doesn't exist, isn't shared with you, or its name
  matches more than one item. vw-exec syncs before every run, so a newly shared item shows up
  on the next try. If it still fails, ask the user for the exact name or the item's id. Don't
  search the vault with `bw list`.
- `the session stopped working`: something else unlocked the vault at the same moment. Run the
  command again.
- **A password that seems wrong** may have just been changed. vw-exec reads the current value
  on every run, so try once more before asking the user.
- `the vault is locked` or `login failed`: the credentials are missing or wrong. Tell the
  user. You can't fix this yourself.
