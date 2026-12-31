# Recipients for the agenix CLI (agenix 0.15). This file is not imported by
# any NixOS configuration; it only tells `agenix -e/-r` who may decrypt.
#
# Each host decrypts with its SSH host key, which is also the default
# `age.identityPaths` in modules/agenix. If a host key is regenerated during a
# reinstall, replace that key and re-encrypt its secrets with `agenix -r`.
let
  tianma2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOgyVAGkEb5wRTHtOQoZEkTsw/CGbMOqMaF8uErIZzn3";
  artax = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG778hm/bSv8TMXrqq3bBLwbfGoVJ84VJlncl/FP5ANo";
in
{
  "agent.age".publicKeys = [ tianma2 ];
  "agent-github-resume-key.age".publicKeys = [ tianma2 ];
  "agent-github-jobbot-key.age".publicKeys = [ tianma2 ];
  "agent-github-token.age".publicKeys = [ tianma2 ];
  "tailscale-artax.age".publicKeys = [ artax ];
  "agent-jev-key.age".publicKeys = [ tianma2 ];
}
