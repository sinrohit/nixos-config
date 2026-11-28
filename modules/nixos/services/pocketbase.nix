{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.pocketbase;
  proxyCfg = cfg.publicProxy;

  siteDir = dir: override:
    if override != null then
      override
    else if cfg.sitePackage != null then
      "${cfg.sitePackage}/${dir}"
    else
      "${cfg.dataDir}/site/${dir}";
in
{
  options.homelab.pocketbase = {
    enable = lib.mkEnableOption "PocketBase backend and static file server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8090;
      description = "Port PocketBase listens on";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Interface PocketBase listens on";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/pocketbase";
      description = "Persistent directory for PocketBase SQLite database and files";
    };

    sitePackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      description = "Optional Nix package providing pb_public/, pb_migrations/, and pb_hooks/";
    };

    publicDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Override directory for static public files (--publicDir)";
    };

    migrationsDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Override directory for migrations (--migrationsDir)";
    };

    hooksDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Override directory for JSVM hooks (--hooksDir)";
    };

    uid = lib.mkOption {
      type = lib.types.int;
      default = 985;
      description = "Fixed UID/GID for the pocketbase user (aligns virtiofs permissions with host)";
    };

    publicProxy = {
      enable = lib.mkEnableOption "hardened loopback Caddy proxy for public PocketBase ingress";

      listenPort = lib.mkOption {
        type = lib.types.port;
        default = 8091;
        description = "Loopback port Caddy listens on for public tunnel traffic";
      };

      upstream = lib.mkOption {
        type = lib.types.str;
        example = "http://10.10.0.14:8090";
        description = "Upstream PocketBase URL";
      };

      maxBodySize = lib.mkOption {
        type = lib.types.str;
        default = "15MB";
        description = "Maximum allowed HTTP request body size";
      };

      contentSecurityPolicy = lib.mkOption {
        type = lib.types.str;
        default = "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' https://fonts.gstatic.com; img-src 'self' data: blob:; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'";
        description = "Content-Security-Policy header applied to non-file responses";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      users.users.pocketbase = {
        isSystemUser = true;
        inherit (cfg) uid;
        group = "pocketbase";
        home = cfg.dataDir;
      };

      users.groups.pocketbase.gid = cfg.uid;

      systemd.tmpfiles.rules =
        [
          "d ${cfg.dataDir} 0750 root pocketbase -"
          "d ${cfg.dataDir}/pb_data 0750 pocketbase pocketbase -"
        ]
        ++ lib.optionals (cfg.sitePackage == null && cfg.publicDir == null) [
          "d ${cfg.dataDir}/site 0750 root pocketbase -"
          "d ${cfg.dataDir}/site/pb_public 0750 root pocketbase -"
          "d ${cfg.dataDir}/site/pb_migrations 0750 root pocketbase -"
          "d ${cfg.dataDir}/site/pb_hooks 0750 root pocketbase -"
        ];

      systemd.services.pocketbase = {
        description = "PocketBase server";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];

        serviceConfig = {
          Type = "simple";
          User = "pocketbase";
          Group = "pocketbase";
          WorkingDirectory = cfg.dataDir;

          ExecStart = lib.concatStringsSep " " [
            "${pkgs.pocketbase}/bin/pocketbase serve"
            "--http=${cfg.host}:${toString cfg.port}"
            "--dir=${cfg.dataDir}/pb_data"
            "--publicDir=${siteDir "pb_public" cfg.publicDir}"
            "--migrationsDir=${siteDir "pb_migrations" cfg.migrationsDir}"
            "--hooksDir=${siteDir "pb_hooks" cfg.hooksDir}"
          ];

          Restart = "on-failure";
          RestartSec = "5s";

          NoNewPrivileges = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectClock = true;
          ProtectHostname = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
          CapabilityBoundingSet = "";
          AmbientCapabilities = "";
          SystemCallArchitectures = "native";
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
          ];
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          ReadWritePaths = [ "${cfg.dataDir}/pb_data" ];
          UMask = "0027";
        };
      };
    })

    (lib.mkIf proxyCfg.enable {
      services.caddy = {
        enable = true;
        globalConfig = lib.mkDefault ''
          auto_https off
        '';
        virtualHosts."http://:${toString proxyCfg.listenPort}".extraConfig = ''
          bind 127.0.0.1

          header {
            Strict-Transport-Security "max-age=31536000; includeSubDomains"
            X-Content-Type-Options "nosniff"
            X-Frame-Options "SAMEORIGIN"
            Referrer-Policy "strict-origin-when-cross-origin"
            -Server
          }

          # Block Admin UI and internal/superuser PocketBase APIs (including _superusers internal ID)
          @blocked path /_ /_/* /api/collections/_superusers /api/collections/_superusers/* /api/collections/pbc_3142635823 /api/collections/pbc_3142635823/* /api/admins /api/admins/* /api/settings /api/settings/* /api/logs /api/logs/* /api/backups /api/backups/* /api/crons /api/crons/* /api/batch /api/batch/* /api/health
          respond @blocked 404

          request_body {
            max_size ${proxyCfg.maxBodySize}
          }

          @site not path /api/files/*
          header @site Content-Security-Policy "${proxyCfg.contentSecurityPolicy}"

          reverse_proxy ${proxyCfg.upstream}
        '';
      };
    })
  ];
}
