{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.ntfy-alerts;
  hostName = config.networking.hostName;

  # Helper that reads NTFY_URL and NTFY_TOPIC from envFile at runtime (keeps secrets out of /nix/store)
  ntfySend = pkgs.writeShellScript "ntfy-send" ''
    set -euo pipefail
    # shellcheck disable=SC1090
    source "${cfg.envFile}"
    title="''${1:-[${hostName}] Alert}"
    priority="''${2:-high}"
    tags="''${3:-warning}"
    body="$(${pkgs.coreutils}/bin/cat)"
    ${pkgs.curl}/bin/curl -fsS \
      -H "Title: $title" \
      -H "Priority: $priority" \
      -H "Tags: $tags" \
      --data-binary "$body" \
      "''${NTFY_URL:-https://ntfy.sh}/$NTFY_TOPIC" >/dev/null
  '';

  ntfyZed = pkgs.writeShellScript "ntfy-zed" ''
    set -euo pipefail
    subject="''${1:-ZFS event on ${hostName}}"
    exec ${ntfySend} "[${hostName}] $subject" "urgent" "floppy_disk,warning"
  '';

  ntfySmartd = pkgs.writeShellScript "ntfy-smartd" ''
    set -euo pipefail
    exec ${ntfySend} "[${hostName}] SMART disk alert" "urgent" "floppy_disk,rotating_light"
  '';
in
{
  options.homelab.ntfy-alerts = {
    enable = lib.mkEnableOption "ntfy push notifications for systemd, ZFS, and SMART failures";

    envFile = lib.mkOption {
      type = lib.types.str;
      description = "Path to environment file defining NTFY_URL and NTFY_TOPIC (e.g. an agenix secret)";
    };

    watchedUnits = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "restic-backups-immich"
        "zfs-scrub"
      ];
      description = "Systemd service names (without .service) to attach onFailure ntfy notifications to";
    };

    watchZfs = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Send ntfy notifications for ZFS Event Daemon (ZED) pool/scrub/IO errors";
    };

    watchSmartd = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable smartd and send ntfy notifications on SMART disk health warnings";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services = {
      "ntfy-notify@" = {
        description = "Send ntfy failure notification for %i";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = pkgs.writeShellScript "ntfy-systemd-notify" ''
            set -euo pipefail
            unit="$1"
            logs="$(${pkgs.systemd}/bin/journalctl -u "$unit" -n 15 --no-pager --output=short-iso 2>&1 || true)"
            printf 'Service %s failed on %s.\n\nRecent logs:\n%s\n' "$unit" "${hostName}" "$logs" \
              | ${ntfySend} "[${hostName}] Failed: $unit" "high" "rotating_light"
          '' + " %i";
        };
      };
    }
    // lib.genAttrs cfg.watchedUnits (_: {
      onFailure = [ "ntfy-notify@%n.service" ];
    });

    services.zfs.zed = lib.mkIf cfg.watchZfs {
      enableMail = false;
      settings = {
        ZED_EMAIL_ADDR = [ "ntfy" ];
        ZED_EMAIL_PROG = "${ntfyZed}";
        ZED_EMAIL_OPTS = "@SUBJECT@";
        ZED_NOTIFY_INTERVAL_SECS = 3600;
        ZED_NOTIFY_VERBOSE = false;
      };
    };

    services.smartd = lib.mkIf cfg.watchSmartd {
      enable = true;
      autodetect = true;
      notifications.mail = {
        enable = true;
        mailer = "${ntfySmartd}";
      };
    };
  };
}
