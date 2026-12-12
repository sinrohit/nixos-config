{ lib, config, ... }:

let
  cfg = config.microvm-base;
in
{
  options.microvm-base = {
    ip = lib.mkOption {
      type = lib.types.str;
      description = "Static IP for this VM on its bridge";
    };

    mac = lib.mkOption {
      type = lib.types.str;
      description = "MAC address of the VM's TAP interface";
    };

    tap = lib.mkOption {
      type = lib.types.str;
      description = "Host TAP interface name (e.g. vm-vaultwarden or dmz-ingress)";
    };

    cid = lib.mkOption {
      type = lib.types.int;
      description = "Unique vsock CID for this VM";
    };

    gateway = lib.mkOption {
      type = lib.types.str;
      default = "10.10.0.1";
      description = "Gateway IP (bridge address)";
    };

    dns = lib.mkOption {
      type = lib.types.str;
      default = "10.0.0.1";
      description = "DNS server (defaults to the pi router)";
    };

    vcpu = lib.mkOption {
      type = lib.types.int;
      default = 1;
      description = "Number of vCPUs";
    };

    mem = lib.mkOption {
      type = lib.types.int;
      default = 512;
      description = "RAM in MB";
    };
  };

  config = {
    microvm = {
      hypervisor = "qemu";
      systemSymlink = true;
      writableStoreOverlay = "/nix/.rw-store";
      socket = "control.socket";
      vsock.cid = cfg.cid;
      inherit (cfg) vcpu mem;

      interfaces = [
        {
          type = "tap";
          id = cfg.tap;
          inherit (cfg) mac;
        }
      ];

      shares = [
        {
          proto = "virtiofs";
          tag = "ro-store";
          source = "/nix/store";
          mountPoint = "/nix/.ro-store";
        }
      ];
    };

    systemd.network = {
      links."10-lan0" = {
        matchConfig.MACAddress = cfg.mac;
        linkConfig.Name = "lan0";
      };

      networks."20-lan0" = {
        matchConfig.Name = "lan0";
        address = [ "${cfg.ip}/24" ];
        gateway = [ cfg.gateway ];
        networkConfig = {
          DHCP = "no";
          IPv6AcceptRA = false;
        };
        linkConfig.RequiredForOnline = "routable";
      };
    };

    networking = {
      useNetworkd = true;
      useDHCP = false;
      nameservers = [ cfg.dns ];
      nftables.enable = true;
      defaultGateway = {
        address = cfg.gateway;
        interface = "lan0";
      };
      # Only accept SSH from the host gateway (clark), never from other VMs
      firewall.extraInputRules = ''
        ip saddr ${cfg.gateway} tcp dport 22 accept
      '';
    };

    boot.loader = {
      grub.enable = lib.mkForce false;
      systemd-boot.enable = lib.mkForce false;
    };

    services = {
      resolved.enable = false;

      openssh = {
        enable = true;
        openFirewall = false;
      };

      journald.settings.Journal = {
        SystemMaxUse = "200M";
        MaxRetentionSec = "7day";
      };
    };

    nix = {
      buildMachines = lib.mkForce [ ];
      optimise.automatic = lib.mkForce false;
      settings.auto-optimise-store = lib.mkForce false;
    };

    # Ephemeral MicroVMs have no persisted /etc/shadow:
    # "*" unlocks SSH pubkey login for rohit while disabling passwords; "!" locks root
    users = {
      mutableUsers = false;
      users = {
        ${config.me.username}.hashedPassword = "*";
        root.hashedPassword = "!";
      };
    };

    security.sudo.wheelNeedsPassword = false;

    nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

    system.stateVersion = "25.11";
  };
}
