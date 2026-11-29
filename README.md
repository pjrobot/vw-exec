# vw-exec

Run a command with secrets from a Vaultwarden vault in its environment, without the secrets
appearing on vw-exec's own output.

```sh
vw-exec -e PGPASSWORD="Postgres backup" -- pg_dump -h db.internal -U backup app > app.sql
```

vw-exec fetches the password of each named item with the Bitwarden CLI (`bw`), exports it to
the command under the name you gave, runs the command, and passes through only the command's
own output. It is one POSIX `sh` script, and needs nothing but `bw` and a shell.

## Why

**Bitwarden has this already; Vaultwarden doesn't.** Bitwarden's Secrets Manager comes with
`bws run`, which does exactly this with machine-account tokens. Vaultwarden does not implement
Secrets Manager, and its maintainers have said it is "not on the roadmap and probably never
will be due to licensing issues" ([dani-garcia/vaultwarden#7457][vw-7457]; see also
[#3368][vw-3368]). If you are on Bitwarden's own servers, use `bws run`.

**The leak is the retrieval step, not the vault.** The usual way to use a vault secret from a
script is `bw get password <item>`, which prints the value to stdout. When a person runs it,
the value goes to a terminal. When an AI agent or a CI job runs it, the value becomes part of
a transcript or a log, and is stored, indexed and sometimes summarised. vw-exec moves the
value straight from `bw` into the child's environment, so it never passes through anything
that records output.

It was extracted from the `vw exec` subcommand of an agent's sandbox wrapper, written after a
database password fetched with `bw get password` ended up in a saved session transcript.

**Using it with an AI agent:** [`examples/hermes/`](examples/hermes/) is a complete setup for
[Hermes Agent](https://github.com/NousResearch/hermes-agent). It covers the sandbox image,
passing the credentials in by name, and a skill that teaches the agent to use vw-exec instead
of `bw get`. The same shape works for any agent that runs shell commands in a container.

## Install

```sh
curl -fsSLo ~/.local/bin/vw-exec https://raw.githubusercontent.com/pjrobot/vw-exec/main/vw-exec
chmod +x ~/.local/bin/vw-exec
```

Or clone the repo and put `vw-exec` on your `PATH`. Read the script first: it is short, and it
handles your vault's master password.

## Usage

```
vw-exec [-q] -e NAME=ITEM [-e NAME=ITEM ...] -- command [args...]

  -e NAME=ITEM  Export ITEM's password to the command as NAME. ITEM is a
                name or id, as `bw get password` takes it. Repeatable.
  -q            Don't print the summary line on stderr.
```

The `--` is required. Unless you pass `-q`, vw-exec prints one line on stderr just before the
command starts, naming the variables it set and never their values:

```
vw-exec: injected 2 variable(s): DB_PASSWORD API_TOKEN
```

Then vw-exec replaces itself with the command (`exec`). Signals, Ctrl-C included, go straight to
the command, stdin and every other open descriptor are the command's own, and the exit status
is the command's. Nothing of vw-exec is left running beside it.

A name may be given once. Names vw-exec needs for itself are refused: `BW_SESSION`,
`BW_CLIENTID`, `BW_CLIENTSECRET`, the master password variable, `IFS`, and anything starting
`_vw_`. Nothing is exported until every item has been read, so an injected `PATH` can't change
which `bw` runs. An item name starting with `-` is refused, because bw would read it as an
option. Use the item's id instead.

### Unlocking

vw-exec tries these in order:

1. **`BW_SESSION`, if it unlocks the vault.** For interactive use, unlock once yourself:
   `export BW_SESSION="$(bw unlock --raw)"`. Nothing else is needed.
2. **A session key cached by an earlier vw-exec run**, in `$VW_EXEC_CACHE_DIR/session`.
3. **A fresh, non-interactive login and unlock.** If `bw` isn't logged in, vw-exec runs
   `bw login --apikey` with `BW_CLIENTID` and `BW_CLIENTSECRET`. It then runs
   `bw unlock --passwordenv BW_PASSWORD`, so the master password is never a process argument,
   and caches the resulting session key.

Then, on every run, it runs `bw sync` before reading anything. `bw get` answers from bw's local
copy of the vault, so without the sync a rotated password would stay stale, and a newly shared
item would stay missing, for as long as the session lasted. If the server can't be reached, the
local copy is used. Set `VW_EXEC_SYNC=0` to skip the sync.

Every `bw` call is made with `--nointeraction`, so bw never waits for input nobody can see.

**One login and unlock at a time.** Each `bw unlock` invalidates every earlier session key for
that bw data directory, and a second login fails while the first holds. So vw-exec takes a lock
in the cache directory around its own login and unlock, and concurrent runs take turns and
reuse each other's key. The lock is a symlink naming its owner as `pid@host`. A lock left by a
dead process on the same host is taken over at once. A lock from another host, such as
another container sharing the cache, can't be checked, so it is taken over after
`VW_EXEC_LOCK_WAIT` seconds. vw-exec can't coordinate with anything else. An unlock by vw-exec ends a `BW_SESSION` you hold in another terminal on the same data
directory, and the reverse. If that happens mid-run, vw-exec says so rather than reporting a
missing item. Give vw-exec its own `BITWARDENCLI_APPDATA_DIR` if you also use `bw` by hand.

| Variable | Meaning |
| --- | --- |
| `BW_SERVER` | Server URL. If `bw` is logged in to a different server, vw-exec logs it out and logs in again here, but only if it has an API key to log in with. URLs are compared the way bw stores them, so a trailing slash or a missing `https://` doesn't count as different. |
| `BW_CLIENTID`, `BW_CLIENTSECRET` | Personal API key (Settings → Security → Keys). Used only when `bw` is not logged in. |
| `VW_EXEC_PASSWORD_ENV` | Name of the variable that holds the master password. Default `BW_PASSWORD`. |
| `VW_EXEC_CACHE_DIR` | Where the session key is cached. Default `$XDG_CACHE_HOME/vw-exec`, or `$HOME/.cache/vw-exec`. Set it to an empty string to cache nothing. With neither `XDG_CACHE_HOME` nor `HOME` set, nothing is cached. |
| `VW_EXEC_SYNC` | `0` skips the `bw sync` before each run. |
| `VW_EXEC_LOCK_WAIT` | Seconds to wait for another run's login and unlock before taking its lock over. Default 30. |

`bw` keeps its own state in `BITWARDENCLI_APPDATA_DIR`, if you set it. vw-exec leaves that to
you.

## Threat model

vw-exec closes one specific path: a secret reaching something that records output because
retrieving it printed it. It does not make a secret safe from the command you hand it to,
or from anything else running as your user.

**What it guarantees**

- No value is written to vw-exec's stdout or stderr. Error messages name the item, never the
  value, and `bw`'s own stderr is discarded rather than relayed.
- No value is a process argument (so none shows in `ps`), and none is written to a file.
- The command does not inherit `BW_SESSION`, `BW_CLIENTID`, `BW_CLIENTSECRET` or the master
  password variable. vw-exec unsets them before it runs the command, and refuses `-e` names that
  would overwrite them or vw-exec's own variables.
- Argument errors are caught before `bw` is called.

**What it does not do**

- **The command's output is not sanitised.** If the command prints its environment, echoes the
  password, or logs its connection string, the value is on your output. Point vw-exec only at
  commands whose output you would share anyway.
- **The command can read the value**, and so can anything it starts. That is the point. This
  is the same trust as `docker run -e`.
- **Anything running as your user can read the environment** of the command while it runs, on
  Linux through `/proc/<pid>/environ`. This is true of every tool that passes secrets through
  the environment.
- **The credentials vw-exec unlocks with are in its own environment.** It strips them from the
  command's, but whatever started vw-exec put them there, and every other process that
  environment reaches has them too. In an agent's sandbox, that means the agent's shell: see
  [`examples/hermes/`](examples/hermes/).
- **The cached session key unlocks the vault.** The key file is always mode 0600: it is
  written to a private temporary file and renamed into place. A cache directory that vw-exec
  creates is mode 0700, and one that others can write to is refused. With `bw`'s local data,
  the key gives read access to the whole vault until the next lock or logout. vw-exec only
  writes it when it did the unlock itself, from a master password that was already in its
  environment. Set `VW_EXEC_CACHE_DIR=` if that trade is wrong for you.
- **Whatever runs vw-exec unattended holds a master password.** `bw unlock` always needs
  one, and Vaultwarden has no service tokens. The only control that means much is which
  account's password it is. Give the agent or job its own Vaultwarden user, and share with it
  a read-only collection holding only the items it needs.

**Values that will not round-trip.** Shell command substitution strips trailing newlines, so a
password ending in a newline loses it. Item names may not contain a newline. A name that
matches more than one item fails rather than picking one: use the item's id.

## Compatibility

Tested here:

- **The bats suite** in `test/` runs vw-exec against `test/stub/bw`. That stand-in models the
  `bw` behaviour vw-exec relies on:
  - the shape of `bw status` output, and URL normalisation;
  - `login --apikey`, `unlock --passwordenv --raw`, and `get password`;
  - an unlock invalidating earlier sessions, and refusing `config server` while logged in;
  - `--nointeraction` on every call.
- **The stub against the real CLI.** The stub's assumptions were checked offline, without
  logging in, against Bitwarden CLI 2026.2.0: the flags exist as used, `bw status` has the
  same JSON shape, and bw normalises the server URL in the same way.
- **Shells:** the script runs under dash, busybox `sh`, `bash --posix` and zsh's `sh`
  emulation.
- **Live use:** the code vw-exec was extracted from was checked live with Bitwarden CLI
  2026.10.1 against Vaultwarden 1.37. That check covered injection, the value staying off the
  output, a missing item, and exit status passing through. This version has not yet been run
  against a live server.

It should work with Bitwarden's own servers too, since it only uses the password-manager CLI.
If you run it against another `bw` or server version, an issue saying whether it worked is
welcome.

## Development

```sh
make lint   # shellcheck
make test   # bats
```

Both run in CI on every push and pull request.

## Licence

MIT. See [LICENSE](LICENSE).

[vw-3368]: https://github.com/dani-garcia/vaultwarden/discussions/3368
[vw-7457]: https://github.com/dani-garcia/vaultwarden/discussions/7457
