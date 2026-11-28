{ config, lib, ... }:

let
  cfg = config.homelab.microvm-host;
  dmzCfg = cfg.dmz;
  egressSet = lib.concatStringsSep ", " dmzCfg.egressIps;
in
{
  options.homelab.microvm-host = {
    enable = lib.mkEnableOption "microVM host bridge and isolation";

    bridgeAddress = lib.mkOption {
      type = lib.types.str;
      default = "10.10.0.1/24";
      description = "IP/prefix assigned to the private microvm bridge on this host";
    };

    externalInterface = lib.mkOption {
      type = lib.types.str;
      default = "eno1";
      description = "Uplink interface for NAT traffic (used when enableNat or dmz.egressIps is set)";
    };

    enableNat = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to NAT all traffic from the private microvm bridge (disabled by default for isolation)";
    };

    dmz = {
      enable = lib.mkEnableOption "separate DMZ bridge (microvm-dmz) for public-facing VMs";

      bridgeAddress = lib.mkOption {
        type = lib.types.str;
        default = "10.20.0.1/24";
        description = "IP/prefix assigned to the DMZ microvm bridge on this host";
      };

      dnsServer = lib.mkOption {
        type = lib.types.str;
        default = "10.0.0.1";
        description = "DNS server IP allowlisted egress VMs may query";
      };

      egressIps = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "10.20.0.10" ];
        description = "DMZ VM IPs permitted strict outbound internet access (DNS + Cloudflare Tunnel ports only, private ranges blocked)";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.network = {
      netdevs = {
        "10-microvm".netdevConfig = {
          Kind = "bridge";
          Name = "microvm";
        };
      }
      // lib.optionalAttrs dmzCfg.enable {
        "12-microvm-dmz".netdevConfig = {
          Kind = "bridge";
          Name = "microvm-dmz";
        };
      };

      networks = {
        "10-microvm" = {
          matchConfig.Name = "microvm";
          addresses = [ { Address = cfg.bridgeAddress; } ];
          networkConfig.ConfigureWithoutCarrier = true;
        };
        # Isolated = true blocks all L2 VM-to-VM traffic on the private bridge
        "11-microvm-tap" = {
          matchConfig.Name = "vm-*";
          networkConfig.Bridge = "microvm";
          bridgeConfig.Isolated = true;
        };
      }
      // lib.optionalAttrs dmzCfg.enable {
        "12-microvm-dmz" = {
          matchConfig.Name = "microvm-dmz";
          addresses = [ { Address = dmzCfg.bridgeAddress; } ];
          networkConfig.ConfigureWithoutCarrier = true;
        };
        # Ingress VM can reach DMZ app VMs, while DMZ app VMs remain isolated from each other
        "13-microvm-dmz-ingress" = {
          matchConfig.Name = "dmz-ingress";
          networkConfig.Bridge = "microvm-dmz";
          bridgeConfig.Isolated = false;
        };
        "14-microvm-dmz-tap" = {
          matchConfig.Name = "dmz-*";
          networkConfig.Bridge = "microvm-dmz";
          bridgeConfig.Isolated = true;
        };
      };
    };

    # Strict per-VM internet egress for DMZ ingress VM(s):
    # - Default-drop forward chain prevents DMZ -> private bridge and DMZ -> LAN/Tailscale
    # - Only allowlisted egressIps may reach DNS (53) and public Cloudflare Tunnel ports (443, 7844)
    boot.kernel.sysctl = lib.mkIf (dmzCfg.enable && dmzCfg.egressIps != [ ]) {
      "net.ipv4.ip_forward" = 1;
    };

    networking = {
      # Prevent NetworkManager from interfering with systemd-networkd bridge/TAP interfaces
      networkmanager.unmanaged = [
        "interface-name:microvm"
        "interface-name:vm-*"
      ]
      ++ lib.optionals dmzCfg.enable [
        "interface-name:microvm-dmz"
        "interface-name:dmz-*"
      ];

      # Optional blanket NAT for private bridge (disabled by default)
      nat = lib.mkIf cfg.enableNat {
        enable = true;
        internalInterfaces = [ "microvm" ];
        inherit (cfg) externalInterface;
      };

      firewall = lib.mkIf (dmzCfg.enable && dmzCfg.egressIps != [ ]) {
        filterForward = true;
        extraForwardRules = ''
          # Allow DMZ ingress VM(s) to resolve DNS via router
          iifname "microvm-dmz" oifname "${cfg.externalInterface}" ip saddr { ${egressSet} } ip daddr ${dmzCfg.dnsServer} udp dport 53 accept
          iifname "microvm-dmz" oifname "${cfg.externalInterface}" ip saddr { ${egressSet} } ip daddr ${dmzCfg.dnsServer} tcp dport 53 accept

          # Allow DMZ ingress VM(s) outbound to Cloudflare Tunnel ports on public internet only (block all private/CGNAT ranges)
          iifname "microvm-dmz" oifname "${cfg.externalInterface}" ip saddr { ${egressSet} } ip daddr != { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16 } udp dport 7844 accept
          iifname "microvm-dmz" oifname "${cfg.externalInterface}" ip saddr { ${egressSet} } ip daddr != { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16 } tcp dport { 443, 7844 } accept
        '';
      };

      nftables.tables.microvm-dmz-nat = lib.mkIf (dmzCfg.enable && dmzCfg.egressIps != [ ]) {
        family = "ip";
        content = ''
          chain postrouting {
            type nat hook postrouting priority srcnat; policy accept;
            oifname "${cfg.externalInterface}" ip saddr { ${egressSet} } masquerade
          }
        '';
      };
    };
  };
}
