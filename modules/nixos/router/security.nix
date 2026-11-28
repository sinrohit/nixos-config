{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.router.security;
in
{
  options.homelab.router.security = {
    enable = lib.mkEnableOption "router security hardening";

    fail2ban = {
      maxretry = lib.mkOption {
        type = lib.types.int;
        default = 3;
        description = "Max failed attempts before banning";
      };
      bantime = lib.mkOption {
        type = lib.types.str;
        default = "3600";
        description = "Ban duration in seconds";
      };
    };

    disableIPv6 = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Disable IPv6 via sysctl (router doesn't support IPv6 yet)";
    };
  };

  config = lib.mkIf cfg.enable {
    networking = {
      useDHCP = false;
      enableIPv6 = !cfg.disableIPv6;
      wireless.enable = false;
      firewall.enable = false; # replaced by homelab.router.firewall (nftables)
      nat.enable = false;
    };

    services = {
      fail2ban = {
        enable = true;
        inherit (cfg.fail2ban) maxretry bantime;
        ignoreIP = [
          "127.0.0.0/8"
          "100.64.0.0/10" # Prevent accidental self-lockout over Tailscale
        ];
        jails.sshd.settings = {
          enabled = true;
          filter = "sshd";
          action = "nftables-allports";
        };
      };

      journald.extraConfig = ''
        SystemMaxUse=500M
        MaxRetentionSec=7day
      '';

      timesyncd.enable = true;
    };

    security = {
      protectKernelImage = true;
      allowUserNamespaces = true;
      unprivilegedUsernsClone = false;
      audit.enable = true;
      auditd.enable = true;
    };

    boot = {
      kernel.sysctl = {
        "net.ipv4.ip_forward" = 1;

        "net.ipv6.conf.all.disable_ipv6" = lib.mkIf cfg.disableIPv6 1;
        "net.ipv6.conf.default.disable_ipv6" = lib.mkIf cfg.disableIPv6 1;

        "kernel.kptr_restrict" = 2;
        "kernel.dmesg_restrict" = 1;
        "kernel.printk" = "3 3 3 3";
        "kernel.unprivileged_bpf_disabled" = 1;
        "net.core.bpf_jit_harden" = 2;

        "net.ipv4.tcp_max_syn_backlog" = 2048;
        "net.ipv4.tcp_synack_retries" = 2;
        "net.ipv4.tcp_syn_retries" = 5;
        "net.ipv4.tcp_rfc1337" = 1;
        "net.ipv4.tcp_syncookies" = 1;

        # Loose reverse-path filtering (compatible with Tailscale exit-node routing)
        "net.ipv4.conf.all.rp_filter" = 2;
        "net.ipv4.conf.default.rp_filter" = 2;

        # Disable ICMP redirects and source routing
        "net.ipv4.conf.all.accept_redirects" = 0;
        "net.ipv4.conf.default.accept_redirects" = 0;
        "net.ipv4.conf.all.secure_redirects" = 0;
        "net.ipv4.conf.default.secure_redirects" = 0;
        "net.ipv4.conf.all.send_redirects" = 0;
        "net.ipv4.conf.default.send_redirects" = 0;
        "net.ipv4.conf.all.accept_source_route" = 0;
        "net.ipv4.conf.default.accept_source_route" = 0;

        # Ignore ICMP broadcast pings and bogus error responses
        "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
        "net.ipv4.icmp_ignore_bogus_error_responses" = 1;

        "net.ipv4.conf.all.log_martians" = 1;
        "net.ipv4.conf.default.log_martians" = 1;
      };

      tmp.cleanOnBoot = true;
    };

    systemd.coredump.enable = false;

    environment.systemPackages = [
      (pkgs.writeScriptBin "router-security-check" ''
        #!${pkgs.bash}/bin/bash
        echo "=== Router Security Status ==="
        echo ""
        echo "Firewall Status:"
        ${pkgs.systemd}/bin/systemctl status nftables.service | ${pkgs.gnugrep}/bin/grep -E "(Active|Loaded)"
        echo ""
        echo "SSH Status:"
        ${pkgs.systemd}/bin/systemctl status sshd.service | ${pkgs.gnugrep}/bin/grep -E "(Active|Loaded)"
        echo ""
        echo "Active Connections:"
        ${pkgs.nettools}/bin/netstat -tn | ${pkgs.gnugrep}/bin/grep ESTABLISHED | wc -l
        echo ""
        echo "Recent SSH Attempts:"
        ${pkgs.systemd}/bin/journalctl -u sshd.service --since "1 hour ago" | ${pkgs.gnugrep}/bin/grep -i "failed\|accepted" | tail -10
        echo ""
        echo "fail2ban Status:"
        ${pkgs.fail2ban}/bin/fail2ban-client status sshd 2>/dev/null || echo "No bans"
        echo ""
      '')
    ]
    ++ (with pkgs; [
      vim
      htop
      tcpdump
      ethtool
      conntrack-tools
      dig
      inetutils
      dnsutils
      nmap
      iptables
      nftables
    ]);
  };
}
