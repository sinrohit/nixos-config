{ config, lib, ... }:

let
  cfg = config.homelab.router.firewall;
  netCfg = config.homelab.router.network;
in
{
  options.homelab.router.firewall = {
    enable = lib.mkEnableOption "nftables firewall and NAT";

    trustedInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "lo"
        "tailscale0"
      ];
      description = "Interfaces that are fully trusted (inbound accepted)";
    };
  };

  config = lib.mkIf cfg.enable {
    networking.nftables = {
      enable = true;
      flushRuleset = false;

      tables = {
        nat = {
          family = "ip";
          content =
            let
              wan = if netCfg.enable then netCfg.wan.interface else "wan0";
              lan = if netCfg.enable then netCfg.lan.interface else "lan0";
            in
            ''
              chain prerouting {
                type nat hook prerouting priority filter; policy accept;

                # Force all LAN DNS through Unbound/AdGuard
                iifname "${lan}" udp dport 53 counter redirect to 53
                iifname "${lan}" tcp dport 53 counter redirect to 53
              }
              chain postrouting {
                type nat hook postrouting priority 100; policy accept;
                oifname "${wan}" masquerade
              }
            '';
        };

        global = {
          family = "inet";
          content =
            let
              wan = if netCfg.enable then netCfg.wan.interface else "wan0";
              lan = if netCfg.enable then netCfg.lan.interface else "lan0";
              # Trusted interfaces (lo, tailscale0) have full inbound access; wan is dropped
              trustedMap = lib.concatMapStringsSep ", " (i: ''"${i}" : accept'') cfg.trustedInterfaces;
            in
            ''
              chain inbound {
                type filter hook input priority 0; policy drop;
                ct state vmap { established : accept, related : accept, invalid : drop }
                iifname vmap { ${trustedMap}, "${wan}" : drop }

                # LAN -> Router: least-privilege only (blocks AdGuard UI :3000 & other local ports)
                iifname "${lan}" udp dport 67 accept
                iifname "${lan}" udp dport 53 accept
                iifname "${lan}" tcp dport 53 accept
                iifname "${lan}" ip protocol icmp icmp type { echo-request, destination-unreachable, time-exceeded } limit rate 10/second accept
                # Rate-limited emergency LAN SSH (key-only) in case Tailscale is down
                iifname "${lan}" tcp dport 22 ct state new limit rate 5/minute accept
              }
              chain forward {
                type filter hook forward priority 0; policy drop;
                ct state vmap { established : accept, related : accept, invalid : drop }

                # Clamp TCP MSS to path MTU (prevents stalls over Tailscale exit node / WAN)
                tcp flags syn / syn,rst tcp option maxseg size set rt mtu

                # Block LAN DNS-over-TLS bypass so DNS stays filtered through AdGuard/Unbound
                iifname "${lan}" oifname "${wan}" tcp dport 853 reject with tcp reset
                iifname "${lan}" oifname "${wan}" udp dport 853 reject

                iifname "${lan}" oifname "${wan}" accept
                # Tailscale exit-node forwarding only (do not allow tailnet -> LAN forwarding)
                iifname "tailscale0" oifname "${wan}" accept
              }
            '';
        };
      };
    };
  };
}
