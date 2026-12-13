{ pkgs, ... }:

pkgs.testers.runNixOSTest {
  name = "pocketbase-proxy-test";

  nodes.server = {
    imports = [ ../modules/nixos/services/pocketbase.nix ];

    homelab.pocketbase = {
      enable = true;
      port = 8090;
      host = "127.0.0.1";
      publicProxy = {
        enable = true;
        listenPort = 8091;
        upstream = "http://127.0.0.1:8090";
      };
    };
  };

  testScript = ''
    start_all()

    server.wait_for_unit("pocketbase.service")
    server.wait_for_open_port(8090)
    server.wait_for_unit("caddy.service")
    server.wait_for_open_port(8091)

    # Confirm publicProxy binds strictly to loopback 127.0.0.1
    listeners = server.succeed("ss -tln | grep ':8091'")
    assert "127.0.0.1:8091" in listeners
    assert "0.0.0.0:8091" not in listeners

    # Confirm direct upstream PocketBase health is healthy
    health_code = server.succeed("curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8090/api/health").strip()
    assert health_code == "200", f"Expected upstream /api/health 200, got {health_code}"

    # Deploy a static file owned root:pocketbase 0640 and verify public proxy serves it for any Host header
    server.succeed(
        "printf '<h1>hello</h1>' > /var/lib/pocketbase/site/pb_public/index.html && "
        "chown root:pocketbase /var/lib/pocketbase/site/pb_public/index.html && "
        "chmod 640 /var/lib/pocketbase/site/pb_public/index.html"
    )

    resp = server.succeed("curl -si -H 'Host: invites.example.com' http://127.0.0.1:8091/")
    assert "HTTP/1.1 200 OK" in resp, f"Expected 200 OK, got:\n{resp}"
    assert "<h1>hello</h1>" in resp
    assert "Content-Security-Policy:" in resp
    assert "Strict-Transport-Security:" in resp
    assert "X-Content-Type-Options: nosniff" in resp
    assert "X-Frame-Options: SAMEORIGIN" in resp

    # Verify all admin & internal PocketBase endpoints return 404 through the public proxy
    blocked_paths = [
        "/_",
        "/_/",
        "/api/collections/_superusers",
        "/api/collections/_superusers/auth-with-password",
        "/api/collections/pbc_3142635823",
        "/api/collections/pbc_3142635823/auth-with-password",
        "/api/admins",
        "/api/settings",
        "/api/logs",
        "/api/backups",
        "/api/crons",
        "/api/batch",
        "/api/health",
    ]
    for path in blocked_paths:
        code = server.succeed(
            f"curl -s -o /dev/null -w '%{{http_code}}' -H 'Host: invites.example.com' http://127.0.0.1:8091{path}"
        ).strip()
        assert code == "404", f"Path {path} returned {code} instead of 404"
  '';
}
