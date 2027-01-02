# Secrets

agenix 0.15 encrypts each secret to the **public SSH keys** listed in
`secrets/agenix-rules.nix`. The ciphertext is committed; the plaintext is not.
At activation, agenix decrypts with the host's SSH private key, which is never
copied into the Nix store.

For a step-by-step walkthrough, including how to share a secret with another
host or a friend, see [`docs/source/secrets.md`](../docs/source/secrets.md).
This file is the short reference.

The dev shell provides the `agenix` CLI and exports `AGENIX_RULES` with an
absolute path to `secrets/agenix-rules.nix`, so commands work from anywhere in
the repository. Secret names are relative to that file: use `agent.age`, not
`secrets/agent.age`.

| File                | Committed? | What it is                                              |
| ------------------- | ---------- | ------------------------------------------------------- |
| `agent.nix`         | no         | Plaintext provider keys and the OpenCode server password. |
| `agent.age`         | yes        | The same secret, encrypted. This is what the config reads. |
| `tailscale-artax.age` | yes      | Encrypted Tailscale auth key for artax's boot autoconnect.  |
| `agenix-rules.nix`  | yes        | Which public keys may decrypt each `.age` file.          |
| `recipient.txt`     | yes        | Legacy native-age recipient from the old workflow; unused. |
| `identity.age`      | no         | Legacy native-age private key; keep as an offline backup only. |

## Recipients

The rules file is used only by the agenix CLI, not by any NixOS module:

```nix
let
  tianma2 = "ssh-ed25519 AAAAC3Nza...";
  artax = "ssh-ed25519 AAAAC3Nza...";
in
{
  "agent.age".publicKeys = [ tianma2 ];
  "tailscale-artax.age".publicKeys = [ artax ];
}
```

Each recipient is the SSH host key from `/etc/ssh/ssh_host_ed25519_key.pub`, which
is also the default `age.identityPaths` in `modules/agenix`. Retrieve a remote
host's key with `ssh-keyscan`; read artax's locally with:

```sh
cat /etc/ssh/ssh_host_ed25519_key.pub
```

artax does not accept remote SSH logins. `configurations/artax/default.nix`
enables a loopback-only sshd solely so `sshd-keygen` creates this host key.

If a host key is regenerated during a reinstall, replace the stale key in
`secrets/agenix-rules.nix` and re-encrypt its secrets **before** activating a
configuration that consumes them. Otherwise activation will produce a machine
that cannot decrypt its own credentials.

## Changing a secret

```sh
$EDITOR secrets/agent.nix
agenix -e agent.age < secrets/agent.nix
agenix -c
git add secrets/agent.age && git commit -m "rotate agent credentials"
```

Piping the plaintext in replaces the secret without decrypting the old
ciphertext, so this works even on a machine that does not hold an identity for
the current file. Without the redirect, `agenix -e` opens `$EDITOR` and needs a
matching private key first.

`-c` checks that the recipients in the ciphertext match the rules file. It does
not decrypt anything, so no private key is needed. A secret encrypted to a key
the host does not hold will build perfectly well and then fail during
activation; there is no build-time check for that.

Outside the dev shell, set `AGENIX_RULES=secrets/agenix-rules.nix` and use the
bare file name, or `cd secrets` and set `AGENIX_RULES=agenix-rules.nix`. The
pinned `nix run github:ryantm/agenix/...` invocation from earlier revisions
still works in place of `agenix`.

To grant a second host or friend access, add their public key to `agent.age`'s
`publicKeys` list, then run `agenix -r` with an identity that can decrypt the
current ciphertext. Only public keys belong in the rules file; a private key
never leaves its owner.

## Credentials

`secrets/agent.nix` currently contains `REPLACE_ME` placeholders. Replace them
with real values before relying on the agent:

- `OPENCODE_SERVER_PASSWORD` — HTTP basic-auth password. Generate one with
  `openssl rand -base64 32`.
- At least one provider key, e.g. `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` or
  `OPENROUTER_API_KEY`. Unused entries cost nothing.

Every value must be a string. `modules/agent` flattens this attribute set into
a sourceable environment file at runtime.

### TypeSafe / Jev key

`agent-jev-key.age` decrypts to a Nix attribute set exporting both
`TYPESAFE_API_KEY` (TypeSafe SDKs and the `typesafe-ai` skill) and `JEV_API_KEY`
(job-bot), bound to the same value via `let` so it appears only once in the
plaintext. `configurations/tianma2/default.nix` declares it as an `age.secrets`
entry and lists it in `mkononenko.agent.secrets.extraNames`, so `opencode-secrets`
renders `/run/agenix/agent-jev-key.env` and the `opencode` unit sources it before
starting. No interactive `export` is needed.

Never paste an API key into an interactive shell: bash saves `export ...` to
`~/.bash_history` in plaintext. To set or rotate the key, put the plaintext in a
root-only temporary file, run
`agenix -e agent-jev-key.age < /tmp/opencode/agent-jev-key.nix`, and `shred -u`
the temporary file. If a key was ever exposed in shell history, **rotate it at
https://console.typesafe.ai/keys** and purge the offending history lines before
re-encrypting; re-encrypting alone does not invalidate the leaked key.

## Deploying tianma2

`tianma2` enables both `mkononenko.agenix` and `mkononenko.agent`. The order
matters:

1. Install the host and read its `/etc/ssh/ssh_host_ed25519_key.pub`.
2. Put that key in `secrets/agenix-rules.nix`, edit `secrets/agent.nix`, and
   re-encrypt `secrets/agent.age` as shown above. Do this **before** the first
   `switch`: `mkononenko.agent` is already enabled in the configuration, and
   activation fails on a secret the host cannot decrypt.
3. Rebuild. Then join the tailnet and expose the server:

   ```sh
   sudo tailscale up --auth-key <key>
   tailscale serve --bg 4096
   ```

`tailscale serve` is intentionally not managed by NixOS: it is node state, and
the tailnet ACLs decide who may connect. The server itself binds only to
`127.0.0.1:4096`.

If the tailnet is renamed, `tailscale serve status` can keep advertising the
old `*.ts.net` name and HTTPS on the new name fails. Reset and recreate it on
tianma2:

```sh
tailscale serve reset
tailscale serve --bg 4096
```

## Boot-time Tailscale authentication on artax

artax stores a reusable Tailscale auth key in agenix as
`tailscale-artax.age`. `services.tailscale.authKeyFile` points at the
decrypted file, and `tailscaled-autoconnect.service` uses it only when the node
is not already `Running`.

Generate a **reusable**, **pre-approved**, non-ephemeral auth key in the
Tailscale admin console. **Turn the Reusable toggle on** and confirm the key's
row in Settings → Keys says `Reusable`. A single-use key is consumed by the
first successful login: artax joins once, then fails the next time
`tailscaled-autoconnect` needs it, which defeats the fallback. Do not paste the
key into a shell history or commit it. Put it in a root-only temporary file,
encrypt it, and delete the plaintext:

```sh
umask 077
read -rsp 'Tailscale auth key: ' KEY; echo
printf '%s' "$KEY" > /tmp/opencode/artax-tailscale-auth-key
unset KEY

cd secrets
AGENIX_RULES=agenix-rules.nix nix run github:ryantm/agenix/5e5b88a0c8e56f291a108c2fe9934054d9745b2e -- -e tailscale-artax.age < /tmp/opencode/artax-tailscale-auth-key
AGENIX_RULES=agenix-rules.nix nix run github:ryantm/agenix/5e5b88a0c8e56f291a108c2fe9934054d9745b2e -- -c
shred -u /tmp/opencode/artax-tailscale-auth-key
cd ..
```

Then rebuild artax:

```sh
sudo nixos-rebuild switch --flake .#artax
```

The auth key is only a fallback for when the node state in
`/var/lib/tailscale` is lost or the node logs out. Disable key expiry for the
artax device in the admin console, or rotate the key before its expiry, so a
future re-login does not fail on an expired key.

## Rotating a running agent

This version of agenix has no `restartUnits`, and the decrypted file lives in
`/run`, so Nix cannot see it change. After re-encrypting:

```sh
sudo systemctl restart opencode.service
```

The two `oneshot` units re-run on every start, so the new credentials are
picked up.
