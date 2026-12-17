{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.lab.docker;
in
{
  options.lab.docker = {
    enable = lib.mkEnableOption "Docker Engine, including Docker Compose";

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Users allowed to use Docker without sudo. This gives them full root access.";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.docker = {
      enable = true;
      package = pkgs.docker_29;
      # Limits log size, as in the Ansible role.
      logDriver = "local";
    };
    users.groups.docker.members = cfg.users;
  };
}
