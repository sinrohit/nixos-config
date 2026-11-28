{ config, inputs, ... }:

{
  imports = [
    inputs.agenix.nixosModules.default
    inputs.microvm.nixosModules.microvm
    ../../modules/nixos/microvm
    ../../modules/nixos/services/cloudflare-tunnel.nix
    ../../modules/nixos/services/pocketbase.nix
  ];

  networking.hostName = "ingress-vm";

  microvm-base = {
    ip = "10.20.0.10";
    mac = "a2:46:7d:b3:c9:15";
    vcpu = 1;
    mem = 384;
    gateway = "10.20.0.1";
  };

  microvm = {
    vsock.cid = 15;
    systemSymlink = true;
    writableStoreOverlay = "/nix/.rw-store";
    socket = "control.socket";
    interfaces = [
      {
        type = "tap";
        id = "dmz-ingress";
        mac = "a2:46:7d:b3:c9:15";
      }
    ];

    # Persistent SSH host key so agenix can decrypt secrets across ephemeral VM reboots
    shares = [
      {
        proto = "virtiofs";
        tag = "ingress-ssh";
        source = "/var/lib/ingress/ssh";
        mountPoint = "/persist/ssh";
      }
    ];
  };

  fileSystems."/persist/ssh".neededForBoot = true;

  services.openssh.hostKeys = [
    {
      path = "/persist/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }
  ];

  age.identityPaths = [ "/persist/ssh/ssh_host_ed25519_key" ];

  homelab.pocketbase.publicProxy = {
    enable = true;
    upstream = "http://10.20.0.14:${toString config.homelab.pocketbase.port}";
  };

  homelab.cloudflare-tunnel = {
    enable = true;
    tunnelName = "clark";
    ingress = [
      {
        hostname = "pb.sinrohit.com";
        service = "http://127.0.0.1:${toString config.homelab.pocketbase.publicProxy.listenPort}";
      }
    ];
  };
}
