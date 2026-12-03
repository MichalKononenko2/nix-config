# Hosts

Each host is a *composition*: it names the hardware it runs on and switches on
the modules it wants. Hosts declare no options of their own, so there is
nothing for {ref}`nix-optionsindex` to render here — the options a host sets are
documented on the module pages under {doc}`../modules/index`.

## `artax`

A laptop. The only desktop machine, and the only one with a home-manager
configuration.

Composition: [`configurations/artax`](https://github.com/MichalKononenko2/nix-config/blob/master/configurations/artax)
imports [`hosts/artax.nix`](https://github.com/MichalKononenko2/nix-config/blob/master/hosts/artax.nix)
— a `nixos-generate-config` hardware scan, not to be edited by hand — plus
every module in [`modules/`](https://github.com/MichalKononenko2/nix-config/blob/master/modules).

Switches on {doc}`../modules/desktop` and
{doc}`../modules/users/mkononenko`, sets `allowUnfree`, and installs a short
list of system-wide tools.

Its home-manager configuration is `mkononenko@artax`, which covers git, the
shell, and direnv.

Tailscale is enabled and authenticates at boot with an auth key stored in
agenix as `tailscale-artax.age`. The SSH daemon is loopback-only: it exists so
agenix has a host identity, not to accept remote logins.

`system.stateVersion` is `25.05`.

## `tianma1`

A headless Hetzner VPS.

Composition: [`configurations/tianma1`](https://github.com/MichalKononenko2/nix-config/blob/master/configurations/tianma1)
imports [`hosts/tianma1/`](https://github.com/MichalKononenko2/nix-config/blob/master/hosts/tianma1)
— bootloader, initrd modules, and a [disko](https://github.com/nix-community/disko)
disk description — plus the baseline and server modules.

Its network configuration in
[`networking.nix`](https://github.com/MichalKononenko2/nix-config/blob/master/configurations/tianma1/networking.nix)
was captured at install time with `nixos-infect` and contains this host's
specific address and interface MAC. It is not portable.

Two things in this configuration are machine-specific rather than reusable and
are kept here on purpose: the root SSH key, and the `nixos-infect` network
capture.

[agenix](../modules/agenix.md) and
[agent](../modules/agent.md) are available but **not** enabled. agenix refuses
to activate without an identity it can decrypt with, and the identity has not
been bound to this host yet; enabling it now would produce a machine that cannot
decrypt what it needs. The procedure is in
[`secrets/README.md`](https://github.com/MichalKononenko2/nix-config/blob/master/secrets/README.md).

`system.stateVersion` is `25.11`.

## `tianma2`

A second headless Hetzner VPS (`5.222.27.111`), configured as the OpenCode
agent host.

Composition: [`configurations/tianma2`](https://github.com/MichalKononenko2/nix-config/blob/master/configurations/tianma2)
imports [`hosts/tianma2/`](https://github.com/MichalKononenko2/nix-config/blob/master/hosts/tianma2),
which records the layout produced by `nixos-infect` — an ext4 root on
`/dev/sda1`, an ESP mounted at `/boot/efi`, and GRUB installed as the removable
EFI image. It also imports
[`networking.nix`](https://github.com/MichalKononenko2/nix-config/blob/master/configurations/tianma2/networking.nix),
which pins the static IPv4 and IPv6 addresses, gateways and interface MAC.

`hosts/tianma2/disk-config.nix` still describes the
[disko](https://github.com/nix-community/disko) layout intended for a future
clean install, but the running host no longer imports it. Hetzner exposes no
NVRAM boot entries, so the firmware boots through
`/boot/efi/EFI/BOOT/BOOTX64.EFI`; keeping the ESP at `/boot/efi` is what makes
that fallback path work.

Unlike `tianma1`, this host enables the
[server](../modules/server.md), [agenix](../modules/agenix.md) and
[agent](../modules/agent.md) modules. The root SSH key is the same as
`tianma1`. The agent account's home and OpenCode state live in `/home/agent`;
`/var/lib/opencode` is no longer used. Provider credentials come from
`secrets/agent.age`, encrypted to this host's SSH key via
`secrets/agenix-rules.nix`; see
[`secrets/README.md`](https://github.com/MichalKononenko2/nix-config/blob/master/secrets/README.md).

`system.stateVersion` is `26.05`.

To configure this machine, install Ubuntu 22.04 and then run ``nixos-infect``.
SSH into the machine and run the following

```
curl https://raw.githubusercontent.com/elitak/nixos-infect/master/nixos-infect | PROVIDER=hetznercloud NIX_CHANNEL=nixos-24.05 bash 2>&1 | tee /tmp/infect.log
```

From that, rebuilding should be done through the usual nix command. This
command was tested on 2026-12-02.

`nixos-infect` leaves `/boot` on the root filesystem and the ESP at
`/boot/efi`; `hosts/tianma2/hardware-configuration.nix` captures that layout so
a rebuild does not try to re-apply the disko description. Build on a
workstation and deploy with `--target-host`; the instance has under 1 GiB of
RAM, which is not enough to build the agent locally.

## `wsl`

Not a machine. An entry point for building a NixOS image that boots inside
Windows Subsystem for Linux, via
[`nixos-wsl`](https://github.com/nix-community/nixos-wsl).

It enables `wsl` and turns off `resolvconf`, which conflicts with WSL's own
resolver.

`system.stateVersion` is `26.05`.
