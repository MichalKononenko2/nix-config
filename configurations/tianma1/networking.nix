{ lib, ... }: {
  # This file was populated at runtime with the networking
  # details gathered from the active system.
  networking = {
    nameservers = [ "8.8.8.8"
 ];
    # Hetzner puts the gateway outside the on-link /32 subnet. Since NixOS
    # 26.11 the default route is only configured as part of the interface
    # whose name or subnet matches the gateway, so the interface is explicit.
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
          { address="95.216.173.92"; prefixLength=32; }
        ];
        ipv6.addresses = [
          { address="2a01:4f9:c014:609e::1"; prefixLength=64; }
{ address="fe80::9000:7ff:fe3a:f7a8"; prefixLength=64; }
        ];
        ipv4.routes = [ { address = "172.31.1.1"; prefixLength = 32; } ];
        ipv6.routes = [ { address = "fe80::1"; prefixLength = 128; } ];
      };

    };
  };
  services.udev.extraRules = ''
    ATTR{address}=="92:00:07:3a:f7:a8", NAME="eth0"

  '';
}

