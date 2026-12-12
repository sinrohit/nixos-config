{ config, inputs, ... }:

{
  imports = [
    inputs.microvm.nixosModules.microvm
    ../../modules/nixos/microvm
    ../../modules/nixos/services/vaultwarden.nix
  ];

  networking.hostName = "vaultwarden-vm";

  microvm-base = {
    ip = "10.10.0.10";
    mac = "a2:46:7d:b3:c9:a9";
    tap = "vm-vaultwarden";
    cid = 10;
    mem = 256;
  };

  microvm.shares = [
    {
      proto = "virtiofs";
      tag = "vaultwarden-data";
      source = "/var/lib/vaultwarden";
      mountPoint = "/var/lib/vaultwarden";
    }
  ];

  homelab.vaultwarden = {
    enable = true;
    port = 8222;
    host = "0.0.0.0";
  };

  # Only allow Caddy on the host gateway (clark) to reach Vaultwarden
  networking.firewall.extraInputRules = ''
    ip saddr ${config.microvm-base.gateway} tcp dport 8222 accept
  '';
}
