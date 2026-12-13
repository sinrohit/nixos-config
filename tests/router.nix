{ pkgs, ... }:

pkgs.testers.runNixOSTest {
  name = "router-test";

  nodes = {
    router =
      { lib, ... }:
      {
        imports = [
          ../modules/nixos/router/adguard.nix
          ../modules/nixos/router/dns.nix
          ../modules/nixos/router/firewall.nix
          ../modules/nixos/router/network.nix
          ../modules/nixos/router/security.nix
        ];

        virtualisation.vlans = [
          1 # eth1 -> WAN
          2 # eth2 -> LAN
        ];

        networking.interfaces = {
          eth1.ipv4.addresses = lib.mkForce [ ];
          eth2.ipv4.addresses = lib.mkForce [ ];
        };

        services.openssh = {
          enable = true;
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            PermitRootLogin = "no";
          };
        };

        homelab.router = {
          network = {
            enable = true;
            wan = {
              interface = "eth1";
              macAddress = "02:00:00:00:00:01";
            };
            lan = {
              interface = "eth2";
              macAddress = "02:00:00:00:00:02";
            };
          };

          dns = {
            enable = true;
            localServices = [ "check" ];
          };

          # Disable remote blocklist fetches inside the offline Nix build sandbox
          adguard.filters = [ ];

          firewall.enable = true;
          security.enable = true;
        };

        # qemu-vm.nix disables timesyncd in VM tests
        services.timesyncd.enable = lib.mkForce false;

        # Static WAN address on test VLAN 1 (no ISP DHCP server in sandbox)
        systemd.network.networks."10-eth1".networkConfig = {
          DHCP = lib.mkForce "no";
          Address = "192.168.1.2/24";
          Gateway = "192.168.1.1";
        };
      };

    lan =
      { lib, pkgs, ... }:
      {
        virtualisation.vlans = [ 2 ];
        networking = {
          useDHCP = false;
          useNetworkd = true;
          interfaces.eth1.ipv4.addresses = lib.mkForce [ ];
        };
        systemd.network = {
          enable = true;
          networks."10-eth1" = {
            matchConfig.Name = "eth1";
            networkConfig.DHCP = "ipv4";
          };
        };
        environment.systemPackages = [
          pkgs.curl
          pkgs.dig
          pkgs.netcat
        ];
      };

    wan =
      { lib, pkgs, ... }:
      {
        virtualisation.vlans = [ 1 ];
        networking = {
          useDHCP = false;
          firewall.enable = false;
          interfaces.eth1.ipv4.addresses = lib.mkForce [
            {
              address = "192.168.1.1";
              prefixLength = 24;
            }
          ];
        };
        systemd.services.dot-stub = {
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart = "${pkgs.python3}/bin/python3 -m http.server 853 --bind 192.168.1.1";
            Restart = "on-failure";
            RestartSec = "1s";
          };
        };
        environment.systemPackages = [
          pkgs.curl
          pkgs.netcat
        ];
      };
  };

  testScript = ''
    start_all()

    router.wait_for_unit("nftables.service")
    router.wait_for_unit("unbound.service")
    router.wait_for_unit("adguardhome.service")
    router.wait_for_unit("sshd.service")
    router.wait_for_unit("fail2ban.service")
    wan.wait_for_unit("dot-stub.service")
    wan.wait_for_open_port(853, "192.168.1.1")

    # Verify hardened router sysctls
    assert router.succeed("sysctl -n net.ipv4.ip_forward").strip() == "1"
    assert router.succeed("sysctl -n net.ipv4.conf.all.rp_filter").strip() == "2"
    assert router.succeed("sysctl -n net.ipv4.tcp_syncookies").strip() == "1"
    assert router.succeed("sysctl -n net.ipv4.conf.all.accept_redirects").strip() == "0"
    assert router.succeed("sysctl -n net.ipv4.conf.all.accept_source_route").strip() == "0"

    # Verify nftables ruleset loaded
    ruleset = router.succeed("nft list ruleset")
    assert "chain inbound" in ruleset
    assert "chain forward" in ruleset
    assert "masquerade" in ruleset

    # LAN client receives a DHCP lease on 10.0.0.0/24 from router
    lan.wait_until_succeeds("ip -4 addr show dev eth1 | grep -q '10.0.0.'")

    # LAN DNS works end-to-end (LAN -> nftables -> AdGuard :53 -> Unbound :5335 -> local-data)
    resolved = lan.succeed("dig +short @10.0.0.1 check.sinrohit.com A").strip()
    assert resolved == "10.0.0.10", f"Expected 10.0.0.10, got {resolved!r}"

    # LAN -> Router: emergency SSH (:22) allowed, AdGuard Web UI (:3000) blocked
    lan.succeed("nc -z -w 2 10.0.0.1 22")
    lan.fail("nc -z -w 2 10.0.0.1 3000")

    # LAN -> WAN: DNS-over-TLS (:853) rejected
    lan.fail("nc -z -w 2 192.168.1.1 853")

    # WAN -> Router: all unsolicited inbound ports dropped (SSH, DNS, AdGuard UI)
    wan.fail("nc -z -w 2 192.168.1.2 22")
    wan.fail("nc -z -w 2 192.168.1.2 53")
    wan.fail("nc -z -w 2 192.168.1.2 3000")
  '';
}
