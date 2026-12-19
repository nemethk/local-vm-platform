{ inputs, ... }:
{
  # Needed by every VM from local-vm-provisioner: without it, the VM may not
  # boot or be reachable. For other machines, import their own
  # hardware-configuration.nix here instead.
  imports = [ inputs.provisioner.nixosModules.base ];

  # The release this VM was created with. Never change it later.
  system.stateVersion = "26.11";

  lab.docker.enable = true;

  # Podman, for containers without root:
  # lab.podman.enable = true;
  # lab.podman.users = [ "your-username" ];

  # K3s server:
  # lab.k3s = {
  #   enable = true;
  #   role = "server";
  # };

  # K3s agent:
  # lab.k3s = {
  #   enable = true;
  #   role = "agent";
  #   serverAddress = "192.168.150.20";
  # };

  # Kata Containers on K3s. Deploy this first, then run "make kata":
  # lab.kata.enable = true;

  # vClusters in Docker, each with its own port. No K3s needed:
  # lab.vind.clusters = {
  #   demo.port = 8443;
  # };
}
