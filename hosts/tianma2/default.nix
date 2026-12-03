{
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    # The layout `nixos-infect` produced, not the disko description in
    # disk-config.nix.
    ./hardware-configuration.nix
  ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  # Static addressing lives in configurations/tianma2/networking.nix. DHCP is
  # explicitly off so it cannot add a second address or default route.
  networking.useDHCP = false;
}
