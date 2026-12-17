{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.lab.k3s;
in
{
  options.lab.k3s = {
    enable = lib.mkEnableOption "K3s";

    role = lib.mkOption {
      type = lib.types.enum [
        "server"
        "agent"
      ];
      description = "Whether this VM runs the cluster or joins one.";
    };

    serverAddress = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "192.168.150.20";
      description = "Address of the server. Only for agents.";
    };

    disable = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "traefik" ];
      description = "Optional components to leave out. Only for the server.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = (cfg.role == "agent") == (cfg.serverAddress != "");
        message = "lab.k3s.serverAddress must be set on agents, and only there.";
      }
      {
        assertion = cfg.role == "server" || cfg.disable == [ ];
        message = "lab.k3s.disable can only be set on the server.";
      }
    ];

    services.k3s = {
      enable = true;
      # vCluster is tested with Kubernetes 1.34 to 1.36.
      package = pkgs.k3s_1_36;
      inherit (cfg) role disable;
      serverAddr = lib.mkIf (cfg.role == "agent") "https://${cfg.serverAddress}:6443";
      # Put there by "make nixos", so it never enters the Nix store.
      tokenFile = lib.mkIf (cfg.role == "agent") "/var/lib/local-vm-platform/k3s-token";
    };

    networking.firewall = {
      allowedTCPPorts = [ 10250 ] ++ lib.optional (cfg.role == "server") 6443;
      allowedUDPPorts = [ 8472 ];
      # Traffic from pods to the node itself.
      trustedInterfaces = [
        "cni0"
        "flannel.1"
      ];
    };
  };
}
