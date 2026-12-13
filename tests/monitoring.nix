{ pkgs, ... }:

let
  ntfyEnv = pkgs.writeText "ntfy.env" ''
    NTFY_URL=http://127.0.0.1:9999
    NTFY_TOPIC=homelab-test
    PUBLIC_SITE_URL=http://127.0.0.1:8085
  '';

  beszelEnv = pkgs.writeText "beszel-agent.env" ''
    KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOWUINFSlhsbwckdAlvE/V1ESIk0yXdVvE/BuMEJpEvl"
  '';
in
pkgs.testers.runNixOSTest {
  name = "monitoring-test";

  nodes.monitor = {
    imports = [
      ../modules/nixos/services/gatus.nix
      ../modules/nixos/services/beszel.nix
      ../modules/nixos/services/ntfy-alerts.nix
    ];

    networking.hostName = "monitor";

    homelab = {
      gatus = {
        enable = true;
        environmentFile = ntfyEnv;
        endpoints = [
          {
            name = "Self";
            group = "Test";
            url = "http://127.0.0.1:8085/health";
            interval = "1m";
            conditions = [ "[STATUS] == 200" ];
          }
        ];
      };

      beszel = {
        hub.enable = true;
        agent = {
          enable = true;
          listen = "127.0.0.1";
          environmentFile = beszelEnv;
        };
      };

      ntfy-alerts = {
        enable = true;
        envFile = "${ntfyEnv}";
        watchedUnits = [ "failing-test" ];
      };
    };

    systemd.services.failing-test = {
      description = "Intentional failing unit for ntfy onFailure test";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.coreutils}/bin/false";
      };
    };

    environment.systemPackages = [ pkgs.python3 ];
  };

  testScript = ''
    start_all()

    monitor.wait_for_unit("gatus.service")
    monitor.wait_for_open_port(8085)
    monitor.wait_for_unit("beszel-hub.service")
    monitor.wait_for_open_port(8095)
    monitor.wait_for_unit("beszel-agent.service")
    monitor.wait_for_open_port(45876)

    # Confirm Gatus and Beszel Hub respond on loopback only
    monitor.succeed("curl -sf http://127.0.0.1:8085/health")
    monitor.succeed("curl -sf http://127.0.0.1:8095/ >/dev/null")
    listeners = monitor.succeed("ss -tln")
    assert "127.0.0.1:8085" in listeners
    assert "127.0.0.1:8095" in listeners
    assert "127.0.0.1:45876" in listeners

    # Start a tiny local HTTP stub for ntfy and trigger a unit failure
    monitor.succeed("""
      python3 -c '
    import http.server, json
    class H(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            length = int(self.headers.get("Content-Length", 0))
            body = self.rfile.read(length).decode()
            with open("/tmp/ntfy-received.json", "w") as f:
                json.dump({"path": self.path, "title": self.headers.get("Title"), "priority": self.headers.get("Priority"), "body": body}, f)
            self.send_response(200)
            self.end_headers()
    http.server.HTTPServer(("127.0.0.1", 9999), H).handle_request()
    ' &
    """)
    monitor.wait_for_open_port(9999)

    monitor.fail("systemctl start failing-test.service")
    monitor.wait_for_file("/tmp/ntfy-received.json")
    payload = monitor.succeed("cat /tmp/ntfy-received.json")
    assert "/homelab-test" in payload, f"Unexpected payload: {payload}"
    assert "[monitor] Failed: failing-test.service" in payload, f"Unexpected payload: {payload}"
  '';
}
