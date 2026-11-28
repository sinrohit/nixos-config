{ config, inputs, ... }:

{
  imports = [
    inputs.microvm.nixosModules.microvm
    ../../modules/nixos/microvm
    ../../modules/nixos/services/pocketbase.nix
  ];

  networking.hostName = "pocketbase-vm";

  microvm-base = {
    ip = "10.20.0.14";
    mac = "a2:46:7d:b3:c9:14";
    vcpu = 1;
    mem = 512;
    gateway = "10.20.0.1";
  };

  microvm = {
    vsock.cid = 14;
    systemSymlink = true;
    writableStoreOverlay = "/nix/.rw-store";
    socket = "control.socket";
    interfaces = [
      {
        type = "tap";
        id = "dmz-pocketbase";
        mac = "a2:46:7d:b3:c9:14";
      }
    ];

    shares = [
      {
        proto = "virtiofs";
        tag = "pocketbase-data";
        source = "/var/lib/pocketbase";
        mountPoint = "/var/lib/pocketbase";
      }
    ];
  };

  homelab.pocketbase = {
    enable = true;
    port = 8090;
    host = "0.0.0.0";
  };

  # Allow Caddy on clark (Tailscale-only Admin UI) and ingress-vm (hardened public proxy)
  networking.firewall.extraInputRules = ''
    ip saddr { ${config.microvm-base.gateway}, 10.20.0.10 } tcp dport 8090 accept
  '';
}
