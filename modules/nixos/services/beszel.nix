{
  config,
  lib,
  ...
}:

let
  hubCfg = config.homelab.beszel.hub;
  agentCfg = config.homelab.beszel.agent;
in
{
  options.homelab.beszel = {
    hub = {
      enable = lib.mkEnableOption "Beszel server monitoring hub";

      host = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "Address Beszel hub listens on";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 8095;
        description = "Port Beszel hub listens on";
      };

      appUrl = lib.mkOption {
        type = lib.types.str;
        default = "https://metrics.sinrohit.com";
        description = "External URL for Beszel hub (used in alert links)";
      };
    };

    agent = {
      enable = lib.mkEnableOption "Beszel server monitoring agent";

      port = lib.mkOption {
        type = lib.types.port;
        default = 45876;
        description = "Port Beszel agent listens on";
      };

      listen = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "Bind address for Beszel agent (use 127.0.0.1 when hub is local, or empty string for tailscale0)";
      };

      allowTailscale = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Allow Beszel hub to scrape this agent over tailscale0";
      };

      environmentFile = lib.mkOption {
        type = lib.types.path;
        description = "Environment file containing KEY=\"ssh-ed25519 ...\" from Beszel hub";
      };

      smartmon = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable S.M.A.R.T. disk health monitoring in the Beszel agent";
      };

      extraFilesystems = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "/media" ];
        description = "Extra mount points to monitor in Beszel";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf hubCfg.enable {
      services.beszel.hub = {
        enable = true;
        inherit (hubCfg) host port;
        environment = {
          APP_URL = hubCfg.appUrl;
        };
      };
    })

    (lib.mkIf agentCfg.enable {
      services.beszel.agent = {
        enable = true;
        openFirewall = false;
        inherit (agentCfg) environmentFile;
        smartmon.enable = agentCfg.smartmon;
        environment = {
          LISTEN = "${agentCfg.listen}:${toString agentCfg.port}";
        }
        // lib.optionalAttrs (agentCfg.extraFilesystems != [ ]) {
          EXTRA_FILESYSTEMS = lib.concatStringsSep "," agentCfg.extraFilesystems;
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.mkIf agentCfg.allowTailscale [
        agentCfg.port
      ];
    })
  ];
}
