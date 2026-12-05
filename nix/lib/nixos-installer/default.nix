{ pkgs
, disko
, flake
, configurationName
, user
, disk
, protectedPartitionIds ? [ ]
}:
let
  inherit (pkgs.lib) concatStringsSep escapeShellArg;
  name = "install-${configurationName}";
  partitionLabels = map (partition: partition.label) (builtins.attrValues disk.content.partitions);
  installer = pkgs.writeShellApplication {
    inherit name;
    runtimeInputs = [
      disko
      pkgs.coreutils
      pkgs.findutils
      pkgs.gnugrep
      pkgs.jq
      pkgs.openssl
      pkgs.util-linux
      pkgs.nixos-enter
      pkgs.nixos-install
    ];
    text = ''
      export installationFlake=${escapeShellArg (toString flake)}
      export installationConfiguration=${escapeShellArg configurationName}
      export installationUser=${escapeShellArg user}
      export systemDisk=${escapeShellArg disk.device}
      export partitionLabels=${escapeShellArg (concatStringsSep " " partitionLabels)}
      export protectedPartitions=${escapeShellArg (concatStringsSep " " protectedPartitionIds)}
    '' + builtins.readFile ./install.sh;
  };
in
{
  type = "app";
  program = "${installer}/bin/${name}";
  meta.description = "Reinstall ${configurationName} from a NixOS live USB";
}
