{
  description = "NixOS configurations of the lab VMs";

  # Exact revisions are pinned in flake.lock. Update them with: make nixos-lock
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    provisioner = {
      url = "github:nemethk/local-vm-provisioner?dir=nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  # Every folder in hosts/ is one VM. Its name must match the inventory.
  outputs =
    { nixpkgs, ... }@inputs:
    {
      nixosConfigurations = builtins.mapAttrs (
        name: _:
        nixpkgs.lib.nixosSystem {
          specialArgs = { inherit inputs; };
          modules = [
            ./modules
            ./hosts/${name}
            { networking.hostName = name; }
          ];
        }
      ) (nixpkgs.lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./hosts));
    };
}
