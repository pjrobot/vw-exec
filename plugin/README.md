# vw-exec for Hermes

Let Hermes use passwords from your Vaultwarden vault without seeing them.
[vw-exec](https://github.com/pjrobot/vw-exec) runs a command with a vault item's
password in its environment, so the password never appears in the agent's
session or in any memory built from it. This plugin tells the agent to use it,
and never to print a secret or the sandbox's environment.

It is not a secret source for Hermes itself. The catalog's `vaultwarden` plugin
loads Hermes' own provider keys at startup; this one is for the credentials the
agent needs for one command: a database password for a backup, a token for a
deploy.

## What it adds

- **An always-on prompt section** (about 700 characters). It tells the agent to
  reach vault passwords only through vw-exec, never to run `bw get`, `bw list`
  or `bw export`, directly or through a wrapper, and never to print the
  environment. It has to be always on:
  the sandbox's environment holds the vault account's master password, and a
  stray `env` while debugging something unrelated is the likeliest leak. An
  on-demand skill would not be loaded in that session.
- **One skill, `vw-exec:vw-exec`.** How to pass a secret to a command, including
  one that wants it in a header or on stdin, and what not to run under vw-exec.

It registers no tools, hooks or middleware.

## Before you install

The plugin only tells the agent how to behave. The terminal sandbox has to be
set up first, as in the
[Hermes example](https://github.com/pjrobot/vw-exec/tree/main/examples/hermes):

1. A Vaultwarden account for the agent, never yours, sharing only a small
   read-only collection.
2. `bw` and vw-exec in the sandbox image.
3. The account's API key and master password passed into the sandbox by name,
   with `docker_forward_env`.

Needs Hermes 0.21.6 or newer.

## Install

```bash
hermes plugins install pjrobot/vw-exec/plugin --enable
```

Restart the gateway once after installing. It has no settings.

## What it can reach

- **The plugin's code makes no network calls**, runs no commands, starts no
  processes and reads no credentials. It reads only its own files.
- **The agent runs vw-exec in the terminal sandbox**, through Hermes' terminal
  tool and its approvals. vw-exec calls `bw`, which talks to your Vaultwarden
  server and caches an unlocked session key in the sandbox.
- **The sandbox's environment holds the vault account's master password and
  API key.** That is how vw-exec unlocks unattended. The prompt section forbids
  printing it, but an instruction is not a control: the limit that holds is
  what that account can read. Rotate its master password if it ever appears in
  a session.
- **A command run under vw-exec can read the password it is given**, and its
  output is not filtered. Point vw-exec only at commands whose output you would
  share anyway.

The full [threat model](https://github.com/pjrobot/vw-exec#threat-model) is in
the main README.

## More

The [repository](https://github.com/pjrobot/vw-exec) holds vw-exec itself, a
POSIX shell script that works with any agent or CI job, its tests, and the
Hermes setup example. MIT licensed.
