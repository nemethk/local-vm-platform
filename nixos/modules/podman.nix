{
  config,
  lib,
  ...
}:
let
  cfg = config.lab.podman;
in
{
  options.lab.podman = {
    enable = lib.mkEnableOption "Podman";

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Existing users who can run containers without root.";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.podman.enable = true;

    # Running without root needs a range of IDs per user. NixOS rewrites these
    # files and only knows the users it declares, not those from cloud-init.
    # Don't declare them in users.users instead: they would lose sudo, and be
    # deleted once the declaration is gone.
    system.activationScripts.podmanRanges = lib.stringAfter [ "users" ] (
      lib.concatMapStrings (user: ''
        if uid=$(id -u ${user}); then
          for file in /etc/subuid /etc/subgid; do
            grep -q "^${user}:" $file || echo "${user}:$((uid * 65536)):65536" >> $file
          done
        fi
      '') cfg.users
    );
  };
}
