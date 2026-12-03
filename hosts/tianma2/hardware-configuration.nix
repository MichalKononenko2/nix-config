# Captured from the live `nixos-infect` install on 2026-12-02.
#
# This describes the machine as it actually is: a single ext4 root on
# /dev/sda1 and a vfat ESP mounted at /boot/efi. It is deliberately not the
# layout in disk-config.nix; that file is a future clean-install description
# and is no longer imported by the running host.
{ ... }:

{
  fileSystems."/" = {
    device = "/dev/disk/by-uuid/f5fe9223-4ea8-479e-b028-dd8dfb3a88c0";
    fsType = "ext4";
  };

  fileSystems."/boot/efi" = {
    device = "/dev/disk/by-uuid/5BE2-E73A";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };

  # Hetzner exposes no NVRAM boot entries (efibootmgr is empty), so the
  # firmware falls back to /boot/efi/EFI/BOOT/BOOTX64.EFI. Installing GRUB as
  # the removable EFI image is what keeps that path bootable.
  boot.loader.efi.efiSysMountPoint = "/boot/efi";
  boot.loader.grub.device = "nodev";

  boot.initrd.availableKernelModules = [
    "ata_piix"
    "uhci_hcd"
    "xen_blkfront"
    "vmw_pvscsi"
  ];
  boot.initrd.kernelModules = [ "nvme" ];
}
