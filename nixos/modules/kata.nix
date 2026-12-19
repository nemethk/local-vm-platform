{
  config,
  lib,
  ...
}:
{
  options.lab.kata.enable = lib.mkEnableOption "what Kata Containers needs from this VM";

  config = lib.mkIf config.lab.kata.enable {
    assertions = [
      {
        assertion = config.lab.k3s.enable;
        message = "lab.kata.enable needs lab.k3s.enable.";
      }
    ];

    # "make kata" installs Kata itself. Its installer can't load these modules,
    # because it doesn't find modprobe on NixOS.
    boot.kernelModules = [
      "vhost"
      "vhost_net"
      "vhost_vsock"
    ];
  };
}
