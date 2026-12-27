{ config, lib, ... }:

let
  cfg = config.homelab.router.adguard;
in
{
  options.homelab.router.adguard = {
    enable = lib.mkEnableOption "AdGuard Home DNS filter";

    host = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Address AdGuard Home web UI listens on (firewalled to tailscale0/lo only)";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3000;
      description = "Port for the AdGuard Home web UI";
    };

    bindHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "0.0.0.0"
      ];
      description = "Addresses AdGuard DNS listens on (firewalled to lan0/tailscale0/lo only)";
    };

    upstreamDns = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "127.0.0.1:5335" ];
      description = "Upstream DNS resolvers (typically local Unbound)";
    };

    blockingMode = lib.mkOption {
      type = lib.types.enum [
        "default"
        "nxdomain"
        "null_ip"
        "custom_ip"
      ];
      default = "nxdomain";
      description = "How to respond to blocked domains";
    };

    ratelimit = lib.mkOption {
      type = lib.types.int;
      default = 0;
      description = "Max DNS requests per second per client (0 = unlimited; port 53 is LAN/Tailscale-only)";
    };

    filters = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption { type = lib.types.str; };
            url = lib.mkOption { type = lib.types.str; };
            id = lib.mkOption { type = lib.types.int; };
            enabled = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
          };
        }
      );
      default = [
        {
          name = "AdGuard DNS filter";
          url = "https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt";
          id = 1;
          enabled = true;
        }
        {
          name = "Steven Black";
          url = "https://raw.githubusercontent.com/sinrohit/hosts/master/hosts";
          id = 2;
          enabled = true;
        }
      ];
      description = "Blocklist filter subscriptions";
    };
  };

  config = lib.mkIf cfg.enable {
    services.adguardhome = {
      enable = true;
      mutableSettings = false;
      settings = {
        http.address = "${cfg.host}:${toString cfg.port}";
        dns = {
          bind_hosts = cfg.bindHosts;
          inherit (cfg) ratelimit;
          port = 53;
          bootstrap_dns = cfg.upstreamDns;
          upstream_dns = cfg.upstreamDns;
          enable_dnssec = true;
          cache_size = 8388608; # 8 MB
          cache_ttl_min = 0;
          cache_ttl_max = 86400;
          blocking_mode = cfg.blockingMode;
          filtering_enabled = true;
          aaaa_disabled = true;
        };
        querylog = {
          enabled = true;
          interval = "168h";
        };
        statistics = {
          enabled = true;
          interval = "24h";
        };
        inherit (cfg) filters;
      };
    };
  };
}
