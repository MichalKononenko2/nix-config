# Secrets

agenix 0.15 encrypts each secret to the **public SSH keys** listed in
`secrets/agenix-rules.nix`. The ciphertext is committed; the plaintext is not.
At activation, agenix decrypts with the host's SSH private key, which is never
copied into the Nix store.

| File                | Committed? | What it is                                              |
| ------------------- | ---------- | ------------------------------------------------------- |
| `agent.nix`         | no         | Plaintext provider keys and the OpenCode server password. |
| `agent.age`         | yes        | The same secret, encrypted. This is what the config reads. |
| `agenix-rules.nix`  | yes        | Which public keys may decrypt each `.age` file.          |
| `recipient.txt`     | yes        | Legacy native-age recipient from the old workflow; unused. |
| `identity.age`      | no         | Legacy native-age private key; keep as an offline backup only. |

## Recipients

The rules file is used only by the agenix CLI, not by any NixOS module:

```nix
let
  tianma2 = "ssh-ed25519 AAAAC3Nza...";
in
{
  "agent.age".publicKeys = [ tianma2 ];
}
```

`tianma2` is the SSH host key from `/etc/ssh/ssh_host_ed25519_key.pub`, which is
also the default `age.identityPaths` in `modules/agenix`. Retrieve it with:

```sh
ssh-keyscan -t ed25519 5.222.27.111
```

If a host key is regenerated during a reinstall, replace the stale key in
`secrets/agenix-rules.nix` and re-encrypt **before** enabling
`mkononenko.agent` on that host. Otherwise activation will produce a machine
that cannot decrypt its own credentials.

## Changing a secret

```sh
$EDITOR secrets/agent.nix
cd secrets
AGENIX_RULES=agenix-rules.nix nix run github:ryantm/agenix/5e5b88a0c8e56f291a108c2fe9934054d9745b2e -- -e agent.age < agent.nix
AGENIX_RULES=agenix-rules.nix nix run github:ryantm/agenix/5e5b88a0c8e56f291a108c2fe9934054d9745b2e -- -c
cd ..
git add secrets/agent.age && git commit -m "rotate agent credentials"
```

`-c` checks that the recipients in the ciphertext match the rules file. It does
not decrypt anything, so no private key is needed. A secret encrypted to a key
the host does not hold will build perfectly well and then fail during
activation; there is no build-time check for that.

To grant a second host access, add its public key to `agent.age`'s `publicKeys`
list, then run `agenix -r` from `secrets/` with the same `AGENIX_RULES` variable.

## Credentials

`secrets/agent.nix` currently contains `REPLACE_ME` placeholders. Replace them
with real values before relying on the agent:

- `OPENCODE_SERVER_PASSWORD` — HTTP basic-auth password. Generate one with
  `openssl rand -base64 32`.
- At least one provider key, e.g. `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` or
  `OPENROUTER_API_KEY`. Unused entries cost nothing.

Every value must be a string. `modules/agent` flattens this attribute set into
a sourceable environment file at runtime.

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

## Rotating a running agent

This version of agenix has no `restartUnits`, and the decrypted file lives in
`/run`, so Nix cannot see it change. After re-encrypting:

```sh
sudo systemctl restart opencode.service
```

The two `oneshot` units re-run on every start, so the new credentials are
picked up.
