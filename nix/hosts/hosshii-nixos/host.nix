let
  identities = import ../../lib/identities.nix;
in
{
  system = "x86_64-linux";
  hostname = "hosshii-nixos";
  username = "hosshii";
  wiredInterface = "enp7s0";
  systemDisk = "/dev/disk/by-id/wwn-0x5001b448be03b57f";
  windowsEspPartition = "cf5d5fff-0681-4f4b-b149-6a286ab89f49";
  identity = identities.hosshii;
}
