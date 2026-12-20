# vw-exec with Hermes Agent

How to let a [Hermes Agent](https://github.com/NousResearch/hermes-agent) use passwords from
a Vaultwarden vault in its terminal tool, without the passwords entering its sessions or its
memory. This is the setup vw-exec was written for.

## The problem

Hermes runs terminal commands in a Docker sandbox, and saves every command's output in the
session. Its memory features read those sessions. If the agent fetches a password with
`bw get password`, the password is printed, so it is saved and remembered from then on.

Hermes can load secrets itself, from Bitwarden Secrets Manager or through Vaultwarden plugins.
Those put secrets into Hermes' own environment when it starts. That suits Hermes' own API
keys. It doesn't help when the agent needs a credential for one command: a database
password for a backup, or a token for a deploy. vw-exec covers that case.

**Give Hermes its own Vaultwarden account, never yours.** Its sandbox holds that account's
master password, so the account's access is the most the agent can ever leak.

## Setup

1. **Make a Vaultwarden user for the agent**, with its own master password. Don't use your own
   account. Whatever runs unattended holds a master password, so the account is the only
   real limit on what it can read.
2. **Share only what it needs.** Put that user in an organisation, and give it a *read-only*
   collection holding just the items the agent should use. Leave out anything that grants
   control of the vault or the machines it runs on.
3. **Create the user's API key**: signed in as the agent's user, go to Settings → Security →
   Keys → View API key.
4. **Install bw and vw-exec in the sandbox image**: [`Dockerfile`](Dockerfile).
5. **Pass the configuration into the sandbox**: [`config.yaml`](config.yaml). The server URL
   and state directories go in `docker_env`. The three credentials go in `docker_forward_env`,
   which passes them by name from Hermes' environment, so they're never written in the
   config. The state directory must be on a volume that persists between tool calls.
6. **Put the credentials in Hermes' `.env`**: [`env.example`](env.example).
7. **Install the plugin**: [`plugin/`](../../plugin/). It adds an always-on prompt section,
   which forbids printing a secret or the environment in every session, and the
   `vw-exec:vw-exec` skill, which tells the agent how to use vw-exec:

   ```sh
   hermes plugins install pjrobot/vw-exec/plugin --enable
   ```

   Then restart the gateway. To use the skill alone, without the always-on section:
   `hermes skills install pjrobot/vw-exec/plugin/skills/vw-exec`, or copy that directory into one
   listed under `skills.external_dirs`. [`plugin/prompt.md`](../../plugin/prompt.md) says how to
   paste the section into `SOUL.md` instead.

Then ask the agent for something that needs a credential, and check what came back. The
session should show the command and its output, plus one line from vw-exec naming the
variable, and never the value:

```
vw-exec: injected 1 variable(s): PGPASSWORD
```

## What this doesn't protect

**The vault account's own credentials are in every sandbox command's environment.**
`docker_forward_env` gives `BW_PASSWORD`, `BW_CLIENTID` and `BW_CLIENTSECRET` to the whole
sandbox, not only to vw-exec. A bare `env` or `printenv`, run while debugging something
unrelated, would put the master password in the session. That is worse than leaking any one
item. The plugin's prompt section forbids printing the environment anywhere in the sandbox,
but it is an instruction, not a control.

**Nothing enforces the plugin or the skill.** The agent can still run `bw get`. The limits
that hold regardless are steps 1 and 2: what the agent's account can read. Keep that collection small,
and rotate the account's master password if it ever appears in a session. The main README's
[threat model](../../README.md#threat-model) covers the rest.
