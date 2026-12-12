let
  rohit = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOWUINFSlhsbwckdAlvE/V1ESIk0yXdVvE/BuMEJpEvl";
  users = [
    rohit
  ];

  clark = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMY+NmD4GBq9Haqa1iBiofEWvsmQh7KgHCP60y6TFLZq";
  pi = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILm4Jfv+D2mUwyEYZ+DBeEBnFFeKxMNoG4ZpvV9VXorQ";
  zion = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOZWNuSlFSzLHVOB59SxltjNDNLYuwKqA4iiKAf4Lo8n";
  ingress-vm = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICRcnqkhb16OnGjPe+Pm5QL91dP5dLWJdX9KQGl51Qyv";

  systems = [
    clark
    pi
    zion
    ingress-vm
  ];
in
{
  "acme-cloudflare.age".publicKeys = users ++ systems;
  "acme-cloudflare-sinrohit.age".publicKeys = users ++ systems;
  "github-runner-nixos-config-macos.age".publicKeys = users ++ systems;
  "github-runner-nixos-config-aarch64-linux.age".publicKeys = users ++ systems;
  "github-runner-nixos-config-x86_64-linux.age".publicKeys = users ++ systems;
  "github-runner-sinrohit.age".publicKeys = users ++ systems;
  "cloudflare-tunnel.age".publicKeys = users ++ systems;
  "cloudflare-tunnel-sinrohit.age".publicKeys = users ++ systems;
  "restic.age".publicKeys = users ++ systems;
  "nextcloud-admin-passwd.age".publicKeys = users ++ systems;
  "forgejo-runner.age".publicKeys = users ++ systems;
  "minio-creds.age".publicKeys = users ++ systems;
  "ente-minio-user.age".publicKeys = users ++ systems;
  "ente-minio-passwd.age".publicKeys = users ++ systems;
  "ente-encryption.age".publicKeys = users ++ systems;
  "ente-hash.age".publicKeys = users ++ systems;
  "ente-jwt.age".publicKeys = users ++ systems;
  "ntfy.age".publicKeys = users ++ systems;
  "beszel-agent.age".publicKeys = users ++ systems;
}
