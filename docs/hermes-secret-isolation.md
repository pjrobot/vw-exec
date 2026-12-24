# Hermes secret isolation for sandbox commands

## Decision

Keep `vw-exec` as the command-side boundary for now. Do not build a Hermes plugin that retrieves Vaultwarden passwords in the gateway and forwards them into terminal commands until Hermes exposes and documents a safe per-invocation secret/environment channel.

The desired property is narrower than “the credentials are not in the sandbox”: the password for one explicitly selected item should reach only one approved command, without appearing in model-visible tool arguments, process arguments, tool logs, or persistent records. A proposal must also preserve the terminal tool's normal approval, cancellation, interruption, and output handling.

## Evidence and options

Hermes' public plugin and terminal interfaces provide useful pieces, but not the required safe injection boundary:

- [`ctx.register_session_env`](https://hermesagent.com/docs/developer-guide/plugins#give-each-sessions-commands-its-own-environment-variables) resolves declared values when commands start, but the documented support is explicitly local-terminal-only. Docker, SSH, Modal and other remote sandboxes do not receive those values. This rules it out for the Docker sandbox in this example; it is not merely an undocumented API.
- `terminal.env_passthrough` forwards configured host environment names to terminal commands, while `terminal.docker_forward_env` explicitly forwards configured host values into Docker containers. They are configuration-level forwarding mechanisms, not a plugin-controlled, per-invocation secret channel. `docker_env` is distinct again: it sets literal configured values in the container. See the [environment passthrough guide](https://hermesagent.com/docs/user-guide/security#environment-variable-passthrough) and [Docker terminal configuration](https://hermesagent.com/docs/user-guide/configuration#docker-backend).
- The [Python plugin SDK guide](https://hermesagent.com/docs/developer-guide/plugins/sdk-guide) documents `services.tools.call(name, args)`, which retains the running tool's selection, approvals and interruption state, and `services.secrets.get(name)` for plugin-declared secrets. These answer how to call a tool without bypassing its approvals and how to read declared plugin secrets; neither provides per-invocation environment injection into remote terminal backends. Secret declarations also do not remove the separate question of how Vaultwarden retrieval runs: invoking `bw` in Hermes versus using the Vaultwarden API directly.
- [Secret-source plugins](https://hermesagent.com/docs/developer-guide/secret-source-plugin) resolve credentials into Hermes process environment at startup. This is useful for configuring Hermes providers, but it is not scoped to one command and does not remove credentials from the agent process.

There is an existing merged upstream implementation, [PR #142008](https://github.com/NousResearch/hermes-agent/pull/142008), for `ctx.register_session_env`; it addresses per-session values for local child processes, not secret injection into a single remote-backend invocation. The precise missing hook is a public terminal-runtime/SDK operation to supply a secret environment override to one selected invocation on remote backends, without putting the value in model-visible arguments, argv, logs, or persistent records. Upstream issue [#175829](https://github.com/NousResearch/hermes-agent/issues/175829) now tracks that request; it is distinct from [PR #142008](https://github.com/NousResearch/hermes-agent/pull/142008), which covers per-session values for local child processes.

Part of this is already proposed upstream. Open [PR #56937](https://github.com/NousResearch/hermes-agent/pull/56937) adds single-use `secret://` references that one foreground `terminal` command can take as environment values, on the local and Docker backends. The value there comes from a masked prompt to the user, so issue #175829 asks for a public way for a plugin to register a value and get the same kind of reference.

| Option | Assessment |
| --- | --- |
| Keep using `vw-exec` in the sandbox | Available today; credentials remain in the sandbox environment, but `vw-exec` strips them from the child command and injects only requested item passwords. This is the current, documented trade-off. |
| Build a plugin tool that fetches a secret then calls `terminal` | The SDK tool-call service preserves normal tool approvals and interruption state, so that concern is answered. Still not acceptable without per-invocation environment injection into remote backends: ordinary tool arguments/results are model-visible. |
| Use Hermes' Docker egress credential-injection proxy | Useful for supported provider HTTP credentials: Docker receives opaque proxy tokens and the proxy substitutes real keys on outbound requests. It is not a general process-environment injection mechanism and does not cover arbitrary values such as `PGPASSWORD`; it cannot replace `vw-exec` for this use. |
| Add a public Hermes SDK/runtime primitive | Recommended prerequisite. Hermes should own injection into a single selected command and define redaction, logging, process-argument, approval, cancellation, and backend semantics. Then `vw-exec` could be replaced or adapted to use that primitive. |

The proposed design also needs a separate decision on how Hermes obtains Vaultwarden credentials. A startup secret source can supply Hermes process credentials, but it does not itself solve command scoping. Avoid implementing Vaultwarden login, key derivation, or decryption in this repository until the runtime boundary is established.

## First implementation slice

If Hermes adds the required public primitive, implement a standalone plugin tool here that:

1. accepts an allowlisted item reference and a command request under the ordinary terminal approval path;
2. injects only the selected value into one invocation, never into argv or model-visible records;
3. tests with a fake backend that the value is absent from tool arguments/results, captured logs, argv, and subsequent invocations;
4. verifies failures, cancellation, and output redaction without contacting a real vault; and
5. documents that the command itself can still read or print its secret, so the command remains trusted.

Before that work, track [upstream issue #175829](https://github.com/NousResearch/hermes-agent/issues/175829) and verify its supported backend coverage. Until then, the existing `vw-exec` sandbox setup remains the supported option; this is a design boundary, not a claim that `vw-exec` removes sandbox credentials.
