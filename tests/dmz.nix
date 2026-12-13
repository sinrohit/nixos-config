{ pkgs, ... }:

let
  tcpListeners = pkgs.writeScript "tcp-listeners" ''
    #!${pkgs.python3}/bin/python3
    import socket, threading, time

    def accept_loop(s):
        while True:
            conn, _ = s.accept()
            conn.close()

    for addr, port in [
        ("10.0.0.1", 53),
        ("10.0.0.50", 8080),
        ("198.51.100.1", 443),
        ("198.51.100.1", 7844),
        ("198.51.100.1", 80),
    ]:
        s = socket.socket()
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind((addr, port))
        s.listen(16)
        threading.Thread(target=accept_loop, args=(s,), daemon=True).start()

    while True:
        time.sleep(3600)
  '';
in
pkgs.testers.runNixOSTest {
  name = "dmz-test";

  nodes = {
    host =
      { lib, ... }:
      {
        imports = [ ../modules/nixos/services/microvm.nix ];

        virtualisation.vlans = [
          1 # eth1 -> uplink (LAN / simulated WAN)
          2 # eth2 -> private microvm bridge (10.10.0.0/24)
          3 # eth3 -> DMZ microvm-dmz bridge (10.20.0.0/24)
        ];

        networking = {
          useDHCP = false;
          useNetworkd = true;
          nftables.enable = true;
          interfaces = {
            eth1.ipv4.addresses = lib.mkForce [ ];
            eth2.ipv4.addresses = lib.mkForce [ ];
            eth3.ipv4.addresses = lib.mkForce [ ];
          };
        };

        systemd.network.networks = {
          "05-uplink" = {
            matchConfig.Name = "eth1";
            address = [ "10.0.0.10/24" ];
            gateway = [ "10.0.0.1" ];
          };
          # Attach test VLAN interfaces to the bridges created by homelab.microvm-host
          "15-test-priv" = {
            matchConfig.Name = "eth2";
            networkConfig.Bridge = "microvm";
          };
          "16-test-dmz" = {
            matchConfig.Name = "eth3";
            networkConfig.Bridge = "microvm-dmz";
          };
        };

        homelab.microvm-host = {
          enable = true;
          externalInterface = "eth1";
          dmz = {
            enable = true;
            dnsServer = "10.0.0.1";
            egressIps = [ "10.20.0.10" ];
          };
        };
      };

    # Simulates home router/DNS (10.0.0.1), a LAN host (10.0.0.50), and public internet (198.51.100.1)
    ext =
      { lib, ... }:
      {
        virtualisation.vlans = [ 1 ];
        networking = {
          useDHCP = false;
          firewall.enable = false;
          interfaces.eth1.ipv4.addresses = lib.mkForce [
            {
              address = "10.0.0.1";
              prefixLength = 24;
            }
            {
              address = "10.0.0.50";
              prefixLength = 24;
            }
          ];
          interfaces.lo.ipv4.addresses = [
            {
              address = "198.51.100.1";
              prefixLength = 32;
            }
          ];
        };

        systemd.services.test-listeners = {
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart = "${tcpListeners}";
            Restart = "on-failure";
            RestartSec = "1s";
          };
        };
      };

    ingress =
      { lib, pkgs, ... }:
      {
        virtualisation.vlans = [ 3 ];
        networking = {
          useDHCP = false;
          firewall.enable = false;
          interfaces.eth1.ipv4.addresses = lib.mkForce [
            {
              address = "10.20.0.10";
              prefixLength = 24;
            }
          ];
          defaultGateway = {
            address = "10.20.0.1";
            interface = "eth1";
          };
        };
        environment.systemPackages = [ pkgs.netcat ];
      };

    dmzapp =
      { lib, pkgs, ... }:
      {
        virtualisation.vlans = [ 3 ];
        networking = {
          useDHCP = false;
          firewall.enable = false;
          interfaces.eth1.ipv4.addresses = lib.mkForce [
            {
              address = "10.20.0.14";
              prefixLength = 24;
            }
          ];
          defaultGateway = {
            address = "10.20.0.1";
            interface = "eth1";
          };
        };
        systemd.services.app-http = {
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart = "${pkgs.python3}/bin/python3 -m http.server 8080 --bind 10.20.0.14";
            Restart = "on-failure";
            RestartSec = "1s";
          };
        };
        environment.systemPackages = [ pkgs.netcat ];
      };

    privapp =
      { lib, pkgs, ... }:
      {
        virtualisation.vlans = [ 2 ];
        networking = {
          useDHCP = false;
          firewall.enable = false;
          interfaces.eth1.ipv4.addresses = lib.mkForce [
            {
              address = "10.10.0.10";
              prefixLength = 24;
            }
          ];
          defaultGateway = {
            address = "10.10.0.1";
            interface = "eth1";
          };
        };
        systemd.services.app-http = {
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart = "${pkgs.python3}/bin/python3 -m http.server 8080 --bind 10.10.0.10";
            Restart = "on-failure";
            RestartSec = "1s";
          };
        };
        environment.systemPackages = [ pkgs.netcat ];
      };
  };

  testScript = ''
    start_all()

    host.wait_for_unit("nftables.service")
    host.wait_for_unit("systemd-networkd.service")
    ext.wait_for_unit("test-listeners.service")
    dmzapp.wait_for_unit("app-http.service")
    privapp.wait_for_unit("app-http.service")
    ingress.wait_for_unit("multi-user.target")

    ext.wait_for_open_port(443, "198.51.100.1")
    dmzapp.wait_for_open_port(8080, "10.20.0.14")
    privapp.wait_for_open_port(8080, "10.10.0.10")

    # Wait until bridges are up on host
    host.wait_until_succeeds("ip -4 addr show dev microvm | grep -q '10.10.0.1'")
    host.wait_until_succeeds("ip -4 addr show dev microvm-dmz | grep -q '10.20.0.1'")

    # 1. Ingress VM CAN reach DMZ app, router DNS (:53), and public Cloudflare ports (:443, :7844)
    ingress.succeed("nc -z -w 2 10.20.0.14 8080")
    ingress.succeed("nc -z -w 2 10.0.0.1 53")
    ingress.succeed("nc -z -w 2 198.51.100.1 443")
    ingress.succeed("nc -z -w 2 198.51.100.1 7844")

    # 2. Ingress VM CANNOT reach non-Cloudflare internet ports, home LAN, or private bridge VMs
    ingress.fail("nc -z -w 2 198.51.100.1 80")
    ingress.fail("nc -z -w 2 10.0.0.50 8080")
    ingress.fail("nc -z -w 2 10.10.0.10 8080")

    # 3. Air-gapped DMZ app VM CANNOT reach internet, router DNS, home LAN, or private bridge VMs
    dmzapp.fail("nc -z -w 2 198.51.100.1 443")
    dmzapp.fail("nc -z -w 2 10.0.0.1 53")
    dmzapp.fail("nc -z -w 2 10.0.0.50 8080")
    dmzapp.fail("nc -z -w 2 10.10.0.10 8080")

    # 4. Private bridge VM CANNOT reach internet, home LAN, or DMZ VMs
    privapp.fail("nc -z -w 2 198.51.100.1 443")
    privapp.fail("nc -z -w 2 10.0.0.50 8080")
    privapp.fail("nc -z -w 2 10.20.0.14 8080")
  '';
}
