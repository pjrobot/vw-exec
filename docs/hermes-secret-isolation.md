# Hermes secret isolation for sandbox commands

## Decision

Keep `vw-exec` as the command-side boundary for now. Do not build a Hermes plugin that retrieves Vaultwarden passwords in the gateway and forwards them into terminal commands until Hermes exposes and documents a safe per-invocation secret/environment channel.

The desired property is narrower than “the credentials are not in the sandbox”: the password for one explicitly selected item should reach only one approved command, without appearing in model-visible tool arguments, process arguments, tool logs, or persistent records. A proposal must also preserve the terminal tool's normal approval, cancellation, interruption, and output handling.

## Evidence and options

Hermes' current public documentation describes plugin tools, secret-source plugins, and terminal backends as separate extension surfaces:

- [Python plugin SDK](https://hermes-agent.nousresearch.com/docs/developer-guide/plugins/sdk-guide) provides plugin tools and services, including named secret access and calls to registered tools. It does not document a public per-command environment injection API for a plugin to invoke the selected terminal backend.
- [Secret-source plugins](https://hermes-agent.nousresearch.com/docs/developer-guide/secret-source-plugin) resolve credentials into Hermes process environment at startup. This is useful for configuring Hermes providers, but it is not scoped to one command and does not remove credentials from the agent process.
- [Terminal backends](https://hermes-agent.nousresearch.com/docs/developer-guide/tools-runtime) execute commands in several environments. Environment passthrough is configuration for terminal execution, not a documented plugin-call interface that scopes a value to one invocation.

These docs establish that the proposed route is not available as a documented public API; they do not prove that no private or newly added implementation exists in every Hermes release. Verify against the target Hermes version before revisiting this decision.

| Option | Assessment |
| --- | --- |
| Keep using `vw-exec` in the sandbox | Available today; credentials remain in the sandbox environment, but `vw-exec` strips them from the child command and injects only requested item passwords. This is the current, documented trade-off. |
| Build a plugin tool that fetches a secret then calls `terminal` | Not acceptable without a per-call environment channel: ordinary tool arguments/results are model-visible, and session-wide environment registration would widen rather than narrow exposure. Calling the terminal tool indirectly must also preserve its approvals. |
| Add a public Hermes SDK/runtime primitive | Recommended prerequisite. Hermes should own injection into a single selected command and define redaction, logging, process-argument, approval, cancellation, and backend semantics. Then `vw-exec` could be replaced or adapted to use that primitive. |

The proposed design also needs a separate decision on how Hermes obtains Vaultwarden credentials. A startup secret source can supply Hermes process credentials, but it does not itself solve command scoping. Avoid implementing Vaultwarden login, key derivation, or decryption in this repository until the runtime boundary is established.

## First implementation slice

If Hermes adds the required public primitive, implement a standalone plugin tool here that:

1. accepts an allowlisted item reference and a command request under the ordinary terminal approval path;
2. injects only the selected value into one invocation, never into argv or model-visible records;
3. tests with a fake backend that the value is absent from tool arguments/results, captured logs, argv, and subsequent invocations;
4. verifies failures, cancellation, and output redaction without contacting a real vault; and
5. documents that the command itself can still read or print its secret, so the command remains trusted.

Before that work, file or locate an upstream Hermes feature request for the per-invocation secret/environment primitive and verify its supported backend coverage. Until then, the existing `vw-exec` sandbox setup remains the supported option; this is a design boundary, not a claim that `vw-exec` removes sandbox credentials.
