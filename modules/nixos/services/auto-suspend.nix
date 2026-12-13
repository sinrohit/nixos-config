{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.autoSuspend;
  idleSeconds = cfg.idleMinutes * 60;
  stateDir = "/run/auto-suspend";
  stateFile = "${stateDir}/idle-since";

  checkScript = pkgs.writeShellApplication {
    name = "auto-suspend-check";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      IDLE_SECONDS=${toString idleSeconds}
      STATE_DIR="${stateDir}"
      STATE_FILE="${stateFile}"

      mkdir -p "$STATE_DIR"

      has_active_session() {
        local sid state
        while read -r sid _; do
          [ -n "$sid" ] || continue
          state="$(loginctl show-session -p State --value "$sid" 2>/dev/null || true)"
          if [ "$state" = "active" ] || [ "$state" = "online" ]; then
            return 0
          fi
        done < <(loginctl list-sessions --no-legend)
        return 1
      }

      if has_active_session; then
        rm -f "$STATE_FILE"
        exit 0
      fi

      # Use monotonic uptime so NTP clock adjustments cannot trigger premature suspend
      read -r uptime_raw _ < /proc/uptime
      now="''${uptime_raw%%.*}"

      if [ ! -f "$STATE_FILE" ]; then
        printf '%s\n' "$now" > "$STATE_FILE"
        echo "No active sessions; starting idle timer (${toString cfg.idleMinutes}m)"
        exit 0
      fi

      idle_since="$(cat "$STATE_FILE" 2>/dev/null || echo "$now")"
      if ! [[ "$idle_since" =~ ^[0-9]+$ ]] || [ "$idle_since" -gt "$now" ]; then
        printf '%s\n' "$now" > "$STATE_FILE"
        exit 0
      fi

      elapsed=$((now - idle_since))
      if [ "$elapsed" -ge "$IDLE_SECONDS" ]; then
        echo "Idle for ''${elapsed}s (>= ''${IDLE_SECONDS}s) with no active sessions; suspending..."
        if systemctl suspend; then
          rm -f "$STATE_FILE"
        else
          echo "Suspend skipped (likely blocked by an active systemd-inhibit lock)"
        fi
      fi
    '';
  };
in
{
  options.homelab.autoSuspend = {
    enable = lib.mkEnableOption "automatic suspend to RAM when no active login sessions exist";

    idleMinutes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = "Minutes without active SSH or local login sessions before suspending";
    };

    checkInterval = lib.mkOption {
      type = lib.types.str;
      default = "1min";
      description = "How often to check for active sessions (systemd time span)";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd = {
      services.auto-suspend = {
        description = "Suspend host after configured idle period with no active login sessions";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe checkScript;
        };
      };

      timers.auto-suspend = {
        description = "Periodically check whether host is idle and should suspend";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = cfg.checkInterval;
          OnUnitActiveSec = cfg.checkInterval;
          Unit = "auto-suspend.service";
        };
      };
    };

    # Reset idle timer after waking from suspend so the host gets a fresh grace period
    powerManagement.resumeCommands = ''
      rm -f ${stateFile}
    '';
  };
}
