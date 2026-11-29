---
name: vaultwarden
description: "How to use a password from the Vaultwarden vault without it entering this conversation: run the command through vw-exec. Load before any task that needs a credential (a database password, an API token) that lives in the vault."
version: 1.0.0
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

When the secret has to appear in the command line itself, wrap the command in `sh -c` with
single quotes, so the inner shell expands the variable and you never see the value:

```sh
vw-exec -e TOKEN="Deploy token" -- sh -c 'curl -fsS -H "Authorization: Bearer $TOKEN" https://api.example.com/deploy'
```

## Don't

- **Don't run `bw get`, `bw list` or `bw export`.** They print secrets.
- **Don't run anything under vw-exec that echoes its environment or configuration**: `env`,
  `printenv`, `set -x`, verbose or debug flags, or a tool's "show config" command. vw-exec
  passes the command's output through unchanged.
- **Don't write a secret to a file** to use it later. Fetch it again with vw-exec when you
  need it.

## When something fails

- `could not read item 'X'`: the item doesn't exist, isn't shared with you, or its name
  matches more than one item. Ask the user for the exact name or the item's id. Don't search
  the vault with `bw list`.
- `the vault is locked` or `login failed`: the credentials are missing or wrong. Tell the
  user. You can't fix this yourself.
