# `mkononenko.jobBot`

```{automodule} mkononenko.jobBot
```

Declared by
[`modules/job-bot/default.nix`](https://github.com/MichalKononenko2/nix-config/blob/master/modules/job-bot/default.nix).

NixOS-side orchestration for the Lean job-bot in the separate `job-bot`
repository, whose newsletter targets formal-methods / verification roles in NYC
(including Jane Street's Formal Methods Engineer). The resume PDF lives in the
separate `resume` repository and is built by its own flake.

## Wiring

This module deliberately does not hard-code a path to a sibling checkout: such
a path is outside the flake root and cannot be evaluated purely. Instead the
host supplies `mkononenko.jobBot.package`, typically from a flake input for the
`job-bot` repository. Until that input is pinned, enable the module only on a
host where the package is provided.

The dev shell exposes `resume` and `job-bot` convenience apps that run the
builds from sibling checkouts when they are present:

```sh
nix run .#resume     # builds ../resume/main.pdf via its flake
nix run .#job-bot    # builds the Lean exe in ../job-bot with lake
```

## Execution and secrets

`systemd.services.job-bot` runs as an unprivileged `jobbot` account with
`ProtectSystem = "strict"` and only `mkononenko.jobBot.outputDir` writable, on
the `mkononenko.jobBot.onCalendar` schedule.

If `mkononenko.jobBot.secrets.name` is set, agenix decrypts that secret into
`/run/agenix`, and `job-bot-secrets` converts the attribute set into a
shell-quoted environment file (the same `jq @sh` bridge as `modules/agent`).
That is where `JEV_API_KEY` and `LLM_API_KEY` belong; no key is ever written to
the Nix store. Leave the name empty until keys are issued, and the bot runs
without external ranking credentials.
