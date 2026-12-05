{ inputs }:
let
  host = import ./host.nix;
  constants = import ../../lib/constants.nix;
  mkHost = import ../../lib/mk-host.nix { inherit inputs; };
  installConfigurationName = "${host.hostname}-install";
  installerName = "install-${host.hostname}";
  installConfiguration = nixos.nixosConfigurations.${host.hostname};
  nixos = mkHost.mkNixosHost {
    inherit host;
    modules = [
      ./configuration.nix
      ./hardware-configuration.nix
      ./ssh.nix
      ../../modules/nixos/limine
      ../../profiles/workstation/nixos.nix
      inputs.disko.nixosModules.disko
      (import ../../lib/nixos-installer/disk.nix {
        name = host.hostname;
        device = host.systemDisk;
      })
    ];
  };
  configuration = installConfiguration.extendModules {
    modules = [
      inputs.home-manager.nixosModules.home-manager
      {
        nixpkgs.overlays = import ../../pkgs/overlays/features/ai.nix { inherit inputs; };

        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          extraSpecialArgs = {
            hostConfig = host;
            inherit constants;
            llmAgentsPkgs = inputs.llm-agents.packages.${host.system};
          };
          users."${host.username}" = import ./home.nix;
        };
      }
    ];
  };
in
{
  nixosConfigurations = {
    "${host.hostname}" = configuration;
    "${installConfigurationName}" = installConfiguration;
  };

  apps.${host.system}.${installerName} = import ../../lib/nixos-installer {
    inherit (installConfiguration) pkgs;
    name = installerName;
    disko = inputs.disko.packages.${host.system}.disko;
    flake = inputs.self;
    configurationName = installConfigurationName;
    disk = installConfiguration.config.disko.devices.disk.${host.hostname};
    user = host.username;
    protectedPartitionIds = [ host.windowsEspPartition ];
  };
}
