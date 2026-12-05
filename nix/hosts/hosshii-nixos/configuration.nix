{ hostConfig, pkgs, ... }:
{
  boot.loader.limine.extraEntries = ''
    /Windows
      protocol: efi
      path: guid(${hostConfig.windowsEspPartition}):/EFI/Microsoft/Boot/bootmgfw.efi
  '';
  boot.kernelParams = [ "module_blacklist=nouveau" ];

  networking.hostName = hostConfig.hostname;
  networking.networkmanager.enable = true;

  programs.zsh = {
    enable = true;
    enableCompletion = false;
  };

  users.users."${hostConfig.username}" = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    shell = pkgs.zsh;
  };

  system.stateVersion = "26.05";
}
