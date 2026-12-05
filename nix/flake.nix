{
  description = "dotfiles managed with NixOS, nix-darwin and Home Manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    brew-nix = {
      url = "github:BatteredBunny/brew-nix";
      inputs.brew-api.follows = "brew-api";
      inputs.nix-darwin.follows = "nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    brew-api = {
      url = "github:BatteredBunny/brew-api";
      flake = false;
    };

    llm-agents.url = "github:numtide/llm-agents.nix";

    op-broker = {
      url = "github:Hosshii/op-broker";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      macbook = import ./hosts/macbook { inherit inputs; };
      devcontainer = import ./hosts/devcontainer { inherit inputs; };
      nixos = import ./hosts/hosshii-nixos { inherit inputs; };
    in
    {
      inherit (macbook) darwinConfigurations;
      inherit (nixos) nixosConfigurations;
      inherit (nixos) apps;
      inherit (devcontainer) homeConfigurations;
      homeManagerModules.devcontainer = import ./profiles/devcontainer/default.nix;
      formatter = macbook.formatter // devcontainer.formatter;

      checks = nixpkgs.lib.recursiveUpdate macbook.checks devcontainer.checks;
    };
}
