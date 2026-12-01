# Recipients for the agenix CLI (agenix 0.15). This file is not imported by
# any NixOS configuration; it only tells `agenix -e/-r` who may decrypt.
#
# tianma2 decrypts with its SSH host key, which is also the default
# `age.identityPaths` in modules/agenix. If the host key is regenerated during
# a reinstall, replace this key and re-encrypt with `agenix -r`.
let
  tianma2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID08IRQEnpw6hqCjNYbIcnATyPENy2r2eAAD0CvkJZDr";
in
{
  "agent.age".publicKeys = [ tianma2 ];
}
