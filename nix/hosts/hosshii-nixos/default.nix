{ inputs }:
let
  host = import ./host.nix;
  constants = import ../../lib/constants.nix;
  mkHost = import ../../lib/mk-host.nix { inherit inputs; };
  configuration = nixos.nixosConfigurations.${host.hostname};
  nixos = mkHost.mkNixosHost {
    inherit host;
    modules = [
      ./configuration.nix
      ./hardware-configuration.nix
      ./ssh.nix
      ../../modules/nixos/limine
      ../../profiles/workstation/nixos.nix
      inputs.home-manager.nixosModules.home-manager
      inputs.disko.nixosModules.disko
      (import ../../lib/nixos-installer/disk.nix {
        name = host.hostname;
        device = host.systemDisk;
      })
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
  inherit (nixos) nixosConfigurations;

  apps.${host.system}."install-${host.hostname}" = import ../../lib/nixos-installer {
    inherit (configuration) pkgs;
    disko = inputs.disko.packages.${host.system}.disko;
    flake = inputs.self;
    configurationName = host.hostname;
    disk = configuration.config.disko.devices.disk.${host.hostname};
    user = host.username;
    protectedPartitionIds = [ host.windowsEspPartition ];
  };
}
