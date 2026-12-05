{ lib, pkgs, ... }:
{
  boot.loader = {
    timeout = lib.mkDefault 5;
    efi.canTouchEfiVariables = true;
    limine = {
      enable = true;
      secureBoot.enable = true;
    };
  };

  environment.systemPackages = [ pkgs.sbctl ];
}
