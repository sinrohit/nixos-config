{
  config,
  lib,
  ...
}:

let
  cfg = config.homelab.gatus;

  publicEndpoints = lib.optionals cfg.enablePublicSiteChecks [
    {
      name = "Public Site";
      group = "Public";
      url = "\${PUBLIC_SITE_URL}";
      interval = "2m";
      conditions = [
        "[STATUS] == 200"
        "[CERTIFICATE_EXPIRATION] > 168h"
      ];
    }
    {
      name = "Public Admin Blocked";
      group = "Public";
      url = "\${PUBLIC_SITE_URL}/_/";
      interval = "5m";
      conditions = [ "[STATUS] == 404" ];
    }
  ];
in
{
  options.homelab.gatus = {
    enable = lib.mkEnableOption "Gatus uptime and health status page";

    address = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address Gatus listens on (keep loopback when behind Caddy)";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8085;
      description = "Port Gatus listens on";
    };

    environmentFile = lib.mkOption {
      type = lib.types.path;
      description = "Environment file with NTFY_URL, NTFY_TOPIC, and optional PUBLIC_SITE_URL";
    };

    enablePublicSiteChecks = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Monitor PUBLIC_SITE_URL and verify /_/ stays blocked";
    };

    endpoints = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      description = "List of Gatus endpoint definitions";
    };
  };

  config = lib.mkIf cfg.enable {
    services.gatus = {
      enable = true;
      openFirewall = false;
      inherit (cfg) environmentFile;

      settings = {
        web = {
          inherit (cfg) address port;
        };

        storage = {
          type = "sqlite";
          path = "/var/lib/gatus/data.db";
        };

        alerting.ntfy = {
          url = "\${NTFY_URL}";
          topic = "\${NTFY_TOPIC}";
          priority = 4;
          default-alert = {
            enabled = true;
            failure-threshold = 3;
            success-threshold = 2;
            send-on-resolved = true;
          };
        };

        endpoints = map (ep: { alerts = [ { type = "ntfy"; } ]; } // ep) (
          cfg.endpoints ++ publicEndpoints
        );
      };
    };
  };
}
