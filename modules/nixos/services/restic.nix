{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.restic;
in
{
  options.homelab.restic = {
    enable = lib.mkEnableOption "restic remote backups";

    immich = {
      repository = lib.mkOption {
        type = lib.types.str;
        default = "sftp:hetzner-storagebox:/backups/immich";
        description = "Remote restic repository URI";
      };

      paths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "/media/immich" ];
        description = "Paths to include in immich backups";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    age.secrets.restic.file = ../../../secrets/restic.age;

    services.restic.backups.immich = {
      inherit (cfg.immich) repository paths;
      passwordFile = config.age.secrets.restic.path;
      exclude = [
        "**/.cache"
        "**/cache"
        "**/tmp"
        "**/*.tmp"
        "**/.Trash-*"
      ];
      initialize = true;
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 4"
        "--keep-monthly 6"
        "--keep-yearly 2"
      ];
      timerConfig = {
        OnCalendar = "02:00";
        RandomizedDelaySec = "30m";
        Persistent = true;
      };
      runCheck = true;
      checkOpts = [ "--read-data-subset=5%" ];
    };

    environment.systemPackages = with pkgs; [
      restic
    ];
  };
}
