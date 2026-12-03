{ lib, ... }:

{
  # Captured from the Hetzner image on 2026-11-30. This file is specific to
  # tianma2 and is not portable to another machine.
  networking = {
    nameservers = [
      "185.12.64.1"
      "185.12.64.2"
      "2a01:4ff:ff00::add:1"
      "2a01:4ff:ff00::add:2"
    ];
    # The interface must be explicit. Hetzner puts the gateway outside the
    # on-link /32 subnet, and since NixOS 26.11 the default route is only
    # configured as part of the interface whose name or subnet matches the
    # gateway. A bare address matches neither and the route is never added.
    defaultGateway = {
      address = "172.31.1.1";
      interface = "eth0";
    };
    defaultGateway6 = {
      address = "fe80::1";
      interface = "eth0";
    };
    dhcpcd.enable = false;
    usePredictableInterfaceNames = lib.mkForce false;
    interfaces = {
      eth0 = {
        ipv4.addresses = [
          {
            address = "5.222.27.111";
            prefixLength = 32;
          }
        ];
        ipv6.addresses = [
          {
            address = "2a01:4f9:c01d:193f::1";
            prefixLength = 64;
          }
        ];
        ipv4.routes = [
          {
            address = "172.31.1.1";
            prefixLength = 32;
          }
        ];
        ipv6.routes = [
          {
            address = "fe80::1";
            prefixLength = 128;
          }
        ];
      };
    };
  };

  services.udev.extraRules = ''
    ATTR{address}=="92:00:0a:a2:c6:9d", NAME="eth0"
  '';
}
