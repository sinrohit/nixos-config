{ config, inputs, ... }:

{
  imports = [
    inputs.microvm.nixosModules.microvm
    ../../modules/nixos/microvm
    ../../modules/nixos/services/trilium.nix
  ];

  networking.hostName = "trilium-vm";

  microvm-base = {
    ip = "10.10.0.12";
    mac = "26:74:91:f8:0e:42";
    tap = "vm-trilium";
    cid = 12;
    vcpu = 2;
    mem = 3072;
  };

  microvm.shares = [
    {
      proto = "virtiofs";
      tag = "trilium-data";
      source = "/media/trilium";
      mountPoint = "/var/lib/trilium";
    }
  ];

  homelab.trilium-server = {
    enable = true;
    port = 8224;
    host = "0.0.0.0";
  };

  # Only allow Caddy on the host gateway (clark) to reach Trilium
  networking.firewall.extraInputRules = ''
    ip saddr ${config.microvm-base.gateway} tcp dport 8224 accept
  '';
}
