<p align="center">
  <img src="assets/icon.png" width="160" alt="">
</p>

<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: light)"
            srcset="assets/title-light.svg">
    <img src="assets/title-dark.svg"
         height="48" alt="vw-exec">
  </picture>
</h1>

Run a command with secrets from a Vaultwarden vault in its environment, without the secrets ever
appearing on vw-exec's own output.

```sh
vw-exec -e PGPASSWORD="Postgres backup" -- pg_dump -h db.example.com -U backup app > app.sql
```

vw-exec reads the password of each named item with the Bitwarden CLI (`bw`), exports it to the
command under the name you gave, and runs the command. Only the command's own output comes
back. It is one POSIX `sh` script, and needs nothing but `bw` and a shell.

## Why

**The leak is the retrieval step, not the vault.** The usual way to use a vault secret in a
script is `bw get password <item>`, which prints the value. When a person runs that, the value
goes to a terminal. When an AI agent or a CI job runs it, the value goes into a transcript or a
log, where it is stored, indexed and sometimes summarised. vw-exec moves the value straight
from `bw` into the command's environment, so it never passes through anything that records
output. It was written after a database password fetched with `bw get password` ended up in an
agent's saved session.

**Bitwarden has this already; Vaultwarden doesn't.** Bitwarden's Secrets Manager comes with
`bws run`, which does the same with machine-account tokens. Vaultwarden doesn't implement
Secrets Manager, and its maintainers have said it is "not on the roadmap and probably never
will be due to licensing issues" ([dani-garcia/vaultwarden#7457][vw-7457]; see also
[#3368][vw-3368]). If you use Bitwarden's own servers, use `bws run` instead.

## Do you need this?

**Maybe not.** If a person is running one command at a terminal, the shell already keeps the
value off the output:

```sh
export BW_SESSION="$(bw unlock --raw)"
PGPASSWORD="$(bw get password "Postgres backup")" pg_dump -h db.example.com -U backup app
```

Other tools are a better fit in these cases:

- **Bitwarden's own servers:** use `bws run` from Secrets Manager. It has real machine
  credentials, which vw-exec can't give you.
- **Interactive use, where you want the vault to stay unlocked between commands:** look at
  [rbw](https://github.com/doy/rbw), an unofficial Bitwarden client that works with
  self-hosted servers and keeps the vault unlocked in a background agent, as ssh-agent does.
- **Not tied to Vaultwarden:** a secret manager built for machines (`op run`, `infisical run`,
  Doppler, `sops exec-env`) does this properly.

**vw-exec is for Vaultwarden, unattended.** It suits CI jobs, cron jobs and AI agents, where
every command runs in a fresh shell and nobody is there to type a master password. That is
where the one-liner stops being enough:

- **bw keeps state, and fresh shells don't.** It wants a login, an unlock, and the session key
  passed to every command. vw-exec logs in with an API key, unlocks from an environment
  variable, caches the key, and syncs before every read, so each command can be run on its own.
- **Concurrent runs break each other.** Every unlock invalidates the earlier session keys, and
  a second login fails while the first is in progress. vw-exec makes them take turns.
- **An agent needs one rule it can follow.** "Always use vw-exec, never run `bw get`" is easy to
  state and easy to check. "Build each command carefully so that nothing prints" is not.
- **The edges are handled and tested.** These cases all have tests:
  - no value on vw-exec's own output, in its error messages, or in its arguments;
  - bw's own credentials stripped from the command's environment;
  - stale items after a password change;
  - Ctrl-C and exit status passing through;
  - injected names that collide with the script's own;
  - a server URL with a trailing slash.

**What it can't do:**

- **It reduces accidental leaks; it doesn't stop deliberate ones.** Running unattended means a
  master password is in the job's environment. A command, or an agent, that prints the
  environment leaks it. vw-exec can't prevent that. Only giving the job its own Vaultwarden
  user, with a small read-only collection, limits the damage.
- **It doesn't filter the command's output.** If the command prints the secret, the secret is
  printed.
- **It reads passwords only:** the item's password field, not other fields, notes or
  attachments.
- **It's a wrapper around `bw`,** so every run pays for starting `bw` (a Node program) a few
  times, plus a sync. That's fine for a backup or a deploy, but not for a tight loop.
- **It has run live against one setup so far,** Vaultwarden with Bitwarden CLI 2026.11.0. See
  [Compatibility](#compatibility).

## Quick start

1. **Install the Bitwarden CLI** ([instructions][bw-cli]) and log in to your server once:

   ```sh
   bw config server https://vault.example.com
   bw login
   ```

2. **Install vw-exec** from the [latest release][releases], checking it against the published
   checksum:

   ```sh
   v=0.2.2
   curl -fsSLO "https://github.com/pjrobot/vw-exec/releases/download/v$v/vw-exec"
   curl -fsSLO "https://github.com/pjrobot/vw-exec/releases/download/v$v/vw-exec.sha256"
   sha256sum -c vw-exec.sha256
   install -m 0755 vw-exec ~/.local/bin/vw-exec
   ```

   On macOS, check it with `shasum -a 256 -c vw-exec.sha256`. Or clone the repo and run
   `mise-tasks/install` (to `/usr/local/bin`; set `PREFIX` to change it). It's a plain
   script, so you don't need [mise](https://mise.jdx.dev); with it, `mise run install`.
   Either way, read the script first: it is short, and it handles your vault's master password.

3. **Unlock, and try it** with any item in your vault:

   ```sh
   export BW_SESSION="$(bw unlock --raw)"
   vw-exec -e TOKEN="My API token" -- sh -c 'echo "the command got ${#TOKEN} characters"'
   ```

   You'll see vw-exec's one line, naming the variable, then the command's output, which shows
   the value's length and not the value:

   ```
   vw-exec: injected 1 variable(s): TOKEN
   the command got 32 characters
   ```

That is all you need at a terminal. To run vw-exec unattended, from a CI job, a cron job or an
agent, see [Running unattended](#running-unattended).

## Usage

```
vw-exec [-q] -e NAME=ITEM [-e NAME=ITEM ...] -- command [args...]

  -e NAME=ITEM  Export ITEM's password to the command as NAME. ITEM is a
                name or id, as `bw get password` takes it. Repeatable.
  -q            Don't print the summary line on stderr.
  -h, --help    Show this help.
  -V, --version Print the version.
```

The `--` is required. Unless you pass `-q`, vw-exec prints one line on stderr just before the
command starts, naming the variables it set and never their values. Then it replaces itself
with the command (`exec`). Signals, Ctrl-C included, go straight to the command, stdin and every
other open file are the command's own, and the exit status is the command's.

**When a secret has to appear in a command line**, put the command in `sh -c '...'` with
single quotes, so that the inner shell expands the variable. Better still, pass the secret on
stdin, because arguments are visible in `ps`:

```sh
vw-exec -e TOKEN="Deploy token" -- sh -c \
  'printf "Authorization: Bearer %s\n" "$TOKEN" | curl -fsS -H @- https://api.example.com/deploy'
```

**Names.** Each name may be given once. vw-exec refuses the names it needs for itself:
`BW_SESSION`, `BW_CLIENTID`, `BW_CLIENTSECRET`, the master password variable, `IFS`, and anything
starting `_vw_`. Nothing is exported until every item has been read, so an injected `PATH` can't
change which `bw` runs.

**Items.** An item is found by name or id, as `bw get password` finds it. A name that matches
more than one item fails rather than picking one, and so does a name starting with `-`, which
bw would read as an option. Use the item's id for either.

## Running unattended

Nobody is there to type a master password, so vw-exec logs in and unlocks by itself, from
environment variables. That means a master password sits in the job's environment. **Make it
the password of an account created for the job, never your own.**

1. **Make a Vaultwarden user for the job**, with its own master password. Don't use your own
   account: whatever runs unattended holds a master password, and the account is the only real
   limit on what it can read.
2. **Share only what it needs**, in a read-only collection holding just those items.
3. **Get the user's API key**: signed in as that user, go to Settings → Security → Keys → View
   API key.
4. **Give the job these variables**, from your CI's secret store or a mode 0600 env file:

   ```sh
   BW_SERVER=https://vault.example.com
   BW_CLIENTID=user.xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
   BW_CLIENTSECRET=...
   BW_PASSWORD=...      # the job user's master password
   ```

Then `vw-exec -e ... -- command` works with no other setup.

### How it unlocks

vw-exec tries these in order:

1. **`BW_SESSION`, if it unlocks the vault.**
2. **A session key cached by an earlier vw-exec run**, in `$VW_EXEC_CACHE_DIR/session`.
3. **A fresh login and unlock.** If `bw` isn't logged in, vw-exec runs `bw login --apikey` with
   `BW_CLIENTID` and `BW_CLIENTSECRET`. Then it runs `bw unlock --passwordenv BW_PASSWORD`, so the
   master password is never a process argument, and caches the session key it gets back.

On every run it then runs `bw sync`, because `bw get` answers from bw's local copy of the vault.
Without the sync, a rotated password would stay stale, and a newly shared item missing, for as
long as the session lasted. If the server can't be reached, the local copy is used.

Every `bw` call is made with `--nointeraction`, so bw never waits for input nobody can see.

**Keep the state between runs.** bw's login and the cached key live in `BITWARDENCLI_APPDATA_DIR`
(bw's own setting) and `VW_EXEC_CACHE_DIR`. In a container, put both on a volume that outlives a
single command. Otherwise every run logs in and unlocks again, which works but is slower.

### Concurrent runs

Each `bw unlock` invalidates every earlier session key for that bw data directory, and a second
login fails while the first is in progress. So vw-exec takes a lock in the cache directory
around its own login and unlock. Runs that start together take turns, and reuse the key the
first one cached.

The lock is a symlink naming its owner as `pid@host`. A lock left by a dead process on the same
host is taken over at once. Any other lock held for longer than `VW_EXEC_LOCK_WAIT` seconds is
taken over too. That covers a lock from another host, such as another container sharing the
cache, whose owner can't be checked. A login and unlock normally take a few seconds, and the
wait is timed per owner, so a queue of runs each holding the lock briefly doesn't count as one
stale lock. If two runs judge the same lock stale at the same moment, both can take it over.
One of them then gets "the session stopped working" and has to be run again.

vw-exec can't coordinate with anything else. Its unlock ends a `BW_SESSION` you hold in another
terminal on the same data directory, and the reverse. If that happens mid-run, vw-exec says so
rather than reporting a missing item. If you also use `bw` by hand, give vw-exec its own
`BITWARDENCLI_APPDATA_DIR`.

### Configuration

| Variable | Meaning |
| --- | --- |
| `BW_SESSION` | Used if it unlocks the vault. |
| `BW_SERVER` | Server URL. If `bw` is logged in to a different server, vw-exec logs it out and logs in here, but only if it has an API key to log in with. A trailing slash or a missing `https://` doesn't count as different. |
| `BW_CLIENTID`, `BW_CLIENTSECRET` | API key for `bw login --apikey`. Used only when `bw` isn't logged in. |
| `BW_PASSWORD` | Master password, for `bw unlock --passwordenv`. |
| `VW_EXEC_PASSWORD_ENV` | The name of the variable holding the master password, if not `BW_PASSWORD`. |
| `VW_EXEC_CACHE_DIR` | Where the session key is cached. Default `$XDG_CACHE_HOME/vw-exec`, or `$HOME/.cache/vw-exec`. An empty string caches nothing, and so does having neither `XDG_CACHE_HOME` nor `HOME`. The lock lives here too, so with no cache, concurrent runs aren't coordinated and can invalidate each other's sessions. |
| `VW_EXEC_SYNC` | `0` skips the `bw sync` before each run. |
| `VW_EXEC_LOCK_WAIT` | Seconds to wait for another run's login and unlock before taking its lock over. Default 30. |
| `BITWARDENCLI_APPDATA_DIR` | bw's own state directory. vw-exec leaves it to you. |

The command gets your environment, plus the names you injected, minus `BW_SESSION`,
`BW_CLIENTID`, `BW_CLIENTSECRET` and the master password variable.

## Using it with an AI agent

**Give the agent its own Vaultwarden account, with its own master password. Never give it
yours.** To run unattended, the agent's environment holds a master password, and one stray
`env` puts that password in the agent's transcript. If it's yours, everything in your vault is
exposed. If it's the agent's own account, sharing only a small read-only collection, the
damage stops at those items. [Running unattended](#running-unattended) has the steps.

[`examples/hermes/`](examples/hermes/) is a complete setup for
[Hermes Agent](https://github.com/NousResearch/hermes-agent):
- the lines that add `bw` and vw-exec to the sandbox image;
- the config that passes the credentials in by name;
- a Hermes plugin, in [`plugin/`](plugin/): an always-on prompt section that forbids printing a
  secret or the environment, and a skill that teaches the agent to use vw-exec instead of
  `bw get`.

The same shape works for any agent that runs shell commands in a container, and the skill's text
works as instructions for other agents too.

## Threat model

vw-exec closes one specific path: a secret reaching something that records output because
retrieving it printed it. It does not make a secret safe from the command you hand it to, or
from anything else running as your user.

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
- **The command can read the value**, and so can anything it starts. That is the point. It is
  the same trust as `docker run -e`.
- **Anything running as your user can read the command's environment** while it runs, on Linux
  through `/proc/<pid>/environ`. This is true of every tool that passes secrets through the
  environment.
- **The credentials vw-exec unlocks with are in its own environment.** It strips them from the
  command's, but whatever started vw-exec put them there, and every other process that
  environment reaches has them too. In an agent's sandbox, that means the agent's shell: see
  [`examples/hermes/`](examples/hermes/).
- **The cached session key unlocks the vault.** The key file is always mode 0600: it is written
  to a private temporary file and renamed into place. A cache directory that vw-exec creates is
  mode 0700, and one that others can write to is refused. With `bw`'s local data, the key gives
  read access to the whole vault until the next lock or logout. vw-exec writes it only when it
  did the unlock itself, from a master password that was already in its environment. Set
  `VW_EXEC_CACHE_DIR=` if that trade is wrong for you.
- **Whatever runs vw-exec unattended holds a master password.** `bw unlock` always needs one,
  and Vaultwarden has no service tokens. The control that matters is which account's password
  it is: see [Running unattended](#running-unattended).

**Values that won't round-trip.** Shell command substitution strips trailing newlines, so a
password ending in a newline loses it. Item names may not contain a newline.

Found a way a value can leak? Please report it privately: see [SECURITY.md](SECURITY.md).

## Compatibility

What has been checked:

- **The test suite** runs vw-exec against `test/stub/bw`, a stand-in for the real CLI. The stub
  models what vw-exec relies on:
  - the shape of `bw status` output, and how bw normalises the server URL;
  - `login --apikey`, `unlock --passwordenv --raw` and `get password`;
  - an unlock invalidating earlier sessions, and `config server` being refused while logged in;
  - `--nointeraction` on every call.
- **The stub against the real CLI.** The stub's assumptions were checked offline, without
  logging in, against Bitwarden CLI 2026.2.0: the flags exist as used, `bw status` has the same
  JSON shape, and bw normalises the server URL the same way.
- **Shells:** the script runs under dash, busybox `sh`, `bash --posix` and zsh's `sh` emulation.
- **Live, 0.1.0:** run unattended by an AI agent (Hermes) in its Docker sandbox, with Bitwarden
  CLI 2026.11.0 against Vaultwarden 1.37.5 (the version the deployment pins; the server doesn't
  report it). It logged in with an API key, unlocked from `BW_PASSWORD`, and cached and reused
  the session. These all behaved as expected:
  - injection through `vw-exec` and through a wrapper that `exec`s it;
  - no value on the output;
  - a missing item failing by name, before the command ran, with exit status 1;
  - `BW_PASSWORD`, `BW_CLIENTID`, `BW_CLIENTSECRET` and `BW_SESSION` absent from the
    command's environment;
  - two runs at once, with a cached session.

  Two logins racing for the lock were tested only against the stub. The script in 0.2.0 to 0.2.2 is
  the same apart from its version line.
- **Hermes plugin, 0.2.0:** `hermes plugins validate` passes, with a `safe` security scan, on
  Hermes Agent v1.0.7 (as `hermes --version` reports it). Installed there from GitHub, its
  skill was listed as `vw-exec:vw-exec` and a new session quoted its prompt section verbatim.

It should also work with Bitwarden's own servers, since it only uses the password-manager CLI.

**Check it against your own vault** with [`scripts/live-check.sh`](scripts/live-check.sh). Make a
throwaway item, run the script, and it prints a line you can paste into a
[compatibility report][new-issue]:

```sh
VW_EXEC_CHECK_ITEM="vw-exec live check" VW_EXEC_CHECK_VALUE="the item's password" \
  scripts/live-check.sh
```

## Development

```sh
mise run lint    # shellcheck
mise run test    # bats
mise run check   # both
```

Both run in CI on every push and pull request, with the tool versions pinned in
`scripts/install-ci-tools.sh`. A change that calls `bw` in a new way needs the stub taught about
it, and a test that the value still doesn't leak. [CLAUDE.md](CLAUDE.md) lists the rules the code
relies on. The changes in each release are in [CHANGELOG.md](CHANGELOG.md).

## Hermes secret isolation

The [Hermes secret isolation design](docs/hermes-secret-isolation.md) explains why the sandbox still uses `vw-exec`, what current Hermes plugin and terminal APIs do and do not provide, and the runtime primitive needed to change that.

## Licence

MIT. See [LICENSE](LICENSE).

[bw-cli]: https://bitwarden.com/help/cli/
[releases]: https://github.com/pjrobot/vw-exec/releases
[new-issue]: https://github.com/pjrobot/vw-exec/issues/new?template=compatibility.md
[vw-3368]: https://github.com/dani-garcia/vaultwarden/discussions/3368
[vw-7457]: https://github.com/dani-garcia/vaultwarden/discussions/7457
