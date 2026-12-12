# Deployment with GitHub actions

Two workflows, split by what they are allowed to do.

## `test.yml` — on every pull request

Runs `nix flake check` with read-only Cachix access (`skipPush: true`, since a
forked pull request has no write token and should not be writing to the cache
anyway).

`nix flake check` is the whole test suite. It evaluates every
`nixosConfigurations` entry and every `nixosModules` entry, builds the
`checks` derivations, and that includes:

| Check           | What it catches                                                   |
| --------------- | ----------------------------------------------------------------- |
| `docs`          | A Sphinx build that fails, or a module that no longer evaluates  |
| `docs-coverage` | A module under `modules/` with no page under `docs/source/modules/` |
| `home-manager`  | A broken file under `home/`, which `nix flake check` otherwise skips |

``skipPush`` is enabled in ``test.yml``. This is because this workflow should not be pushing
to the cachix cache from a pull request. Pushes to ``cachix`` are only done when the master
branch is built.

## `build_docs.yml` — on every push to `master`

Builds `.#docs` and deploys it to GitHub Pages. This is the only workflow with
a Cachix write token, so merged work populates the cache for everyone else. The
token is stored as the `CACHIX_AUTH_TOKEN` repository Actions secret and passed
to `cachix-action` with `authToken:`. It is deliberately not stored with agenix:
a GitHub-hosted runner has no host identity and cannot decrypt this repository's
secrets.

Before the first deployment, create a **github-pages** environment in the
repository settings and set its branch protections. The deploy job names it
explicitly, and GitHub will refuse to deploy without the environment's
approval rules satisfied.

## Deploying `tianma2`

The OpenCode agent on `tianma2` is installed with `nixos-infect`, then
rebuilt from this repository. The secret has to be bound to the host key before
the first `switch`, because activation fails on a secret the host cannot
decrypt.

1. **Install the base system.** Provision the Hetzner instance, note its
   address, gateway, DNS, NIC MAC and disk layout, then run `nixos-infect` as
   described in `docs/source/hosts/index.md`. Record the resulting layout in
   `hosts/tianma2/hardware-configuration.nix` and reconcile
   `configurations/tianma2/networking.nix` with the live values.

2. **Bind the secret.** Read `/etc/ssh/ssh_host_ed25519_key.pub` from the new
   host, replace the recipient in `secrets/agenix-rules.nix`, put real
   credentials in `secrets/agent.nix`, and re-encrypt `secrets/agent.age`. See
   {doc}`secrets` for the full encryption and verification workflow.

3. **Build locally and activate.**

   ```sh
   nix build .#nixosConfigurations.tianma2.config.system.build.toplevel
   nixos-rebuild switch --flake .#tianma2 --target-host root@5.222.27.111
   ```

   Build on a workstation, not on the VPS: the instance has under 1 GiB of RAM,
   which is not enough to evaluate and build the agent. `switch` installs the
   bootloader and activates the new userspace while the old kernel keeps
   running, so reboot at a convenient moment to pick up the new kernel.

4. **Expose the agent.**

   ```sh
   sudo tailscale up --auth-key <key>
   tailscale serve --bg 4096
   ```

   Verify with `hostname`, `ip -br a`, `systemctl status opencode`,
   `ls -l /run/agenix/agent`, `ss -ltnp | grep 4096`, and `tailscale status`.
   The auth key is deliberately not stored in this repository; the tailnet ACLs
   and `OPENCODE_SERVER_PASSWORD` are the two access controls.

   If the tailnet is renamed, `tailscale serve status` may still advertise the
   old `*.ts.net` name and HTTPS on the new name will fail. Reset and recreate
   the mapping:

   ```sh
   tailscale serve reset
   tailscale serve --bg 4096
   ```

   From another tailnet node, verify the new name returns the agent UI and
   that the API rejects unauthenticated requests:

   ```sh
   curl -sS -o /dev/null -w '%{http_code}\n' https://tianma-2.<tailnet>.ts.net/
   # 200
   curl -sS -o /dev/null -w '%{http_code}\n' https://tianma-2.<tailnet>.ts.net/api/info
   # 401
   ```
