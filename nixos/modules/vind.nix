# vCluster in Docker. NixOS installs the tools; "make nixos" then creates the
# clusters listed here, because the vCluster CLI can't be run during a build.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.lab.vind;

  # Keep in step with vcluster_version in the Ansible group_vars ("make test"
  # compares them). The version in nixpkgs is older and no longer supported.
  version = "0.37.9";

  vcluster = pkgs.stdenvNoCC.mkDerivation {
    pname = "vcluster";
    inherit version;
    src = pkgs.fetchurl {
      url = "https://github.com/loft-sh/vcluster/releases/download/v${version}/vcluster-linux-amd64";
      sha256 = "b3c6bf94daf5de6601aaed93e9be5eba9e315de5a918a983453156846c074708";
    };
    dontUnpack = true;
    installPhase = "install -D -m 0755 $src $out/bin/vcluster";
  };
in
{
  options.lab.vind.clusters = lib.mkOption {
    default = { };
    example = {
      demo.port = 8443;
    };
    description = "vClusters in Docker on this VM, by name. This also enables Docker.";
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          port = lib.mkOption {
            type = lib.types.port;
            description = "Port of the cluster's API on this VM.";
          };
          values = lib.mkOption {
            type = (pkgs.formats.json { }).type;
            default = { };
            description = "Optional vcluster.yaml settings.";
          };
        };
      }
    );
  };

  config = lib.mkIf (cfg.clusters != { }) {
    assertions = [
      {
        assertion = lib.allUnique (lib.mapAttrsToList (_: c: c.port) cfg.clusters);
        message = "Every cluster in lab.vind.clusters needs its own port.";
      }
      {
        assertion = lib.all (n: builtins.match "[a-z]([a-z0-9-]{0,38}[a-z0-9])?" n != null) (
          lib.attrNames cfg.clusters
        );
        message = "Names in lab.vind.clusters may contain only lowercase letters, digits and hyphens.";
      }
    ];
    lab.docker.enable = true;
    environment.systemPackages = [ vcluster ];
    boot.kernelModules = [
      "overlay"
      "bridge"
      "br_netfilter"
    ];
  };
}
