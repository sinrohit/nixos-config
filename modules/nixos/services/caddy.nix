{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.caddy;
in
{
  options.homelab.caddy = {
    enable = lib.mkEnableOption "Caddy reverse proxy for homelab services";

    email = lib.mkOption {
      type = lib.types.str;
      default = "rsrohitsingh682@gmail.com";
      description = "Email for ACME registration";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = "sinrohit.com";
      description = "Root domain";
    };

    cloudflareTokenFile = lib.mkOption {
      type = lib.types.str;
      description = "Path to file containing CLOUDFLARE_DNS_API_TOKEN=...";
    };

    allowedInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "tailscale0" ];
      description = "Network interfaces allowed to reach Caddy on ports 80 and 443";
    };

    virtualHosts = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Caddy virtual hosts to configure, merged into services.caddy.virtualHosts.";
    };

  };

  config = lib.mkIf cfg.enable {

    # Only expose Caddy on allowed interfaces (Tailscale by default, not LAN)
    networking.firewall.interfaces = lib.genAttrs cfg.allowedInterfaces (_: {
      allowedTCPPorts = [
        80
        443
      ];
    });

    # Caddy with the Cloudflare DNS plugin for DNS-01 challenges
    services.caddy = {
      enable = true;

      package = pkgs.caddy.withPlugins {
        plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
        hash = "sha256-rpvV/CHi6aqTqJbMtoSDuOUIENkhOdXwbOiXtOkJEmw=";
      };

      # Global options block — sets ACME defaults for all vhosts
      globalConfig = ''
        email ${cfg.email}

        acme_dns cloudflare {env.CLOUDFLARE_DNS_API_TOKEN}
      '';

      environmentFile = cfg.cloudflareTokenFile;

      virtualHosts = lib.mapAttrs (
        name: vhost:
        vhost
        // {
          extraConfig = ''
            ${lib.optionalString (!(lib.hasPrefix "http://" name)) ''
              tls {
                dns cloudflare {env.CLOUDFLARE_DNS_API_TOKEN}
                propagation_delay 15s
                propagation_timeout -1
              }
            ''}
            header {
              Strict-Transport-Security "max-age=31536000; includeSubDomains"
              X-Content-Type-Options "nosniff"
              X-Frame-Options "SAMEORIGIN"
              Referrer-Policy "strict-origin-when-cross-origin"
              -Server
            }
            ${vhost.extraConfig or ""}
          '';
        }
      ) cfg.virtualHosts;

    };
  };
}
