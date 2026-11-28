{
  inputs,
  pkgs,
  config,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ./disko-media.nix
    inputs.agenix.nixosModules.default
    inputs.disko.nixosModules.default

    # nixos services
    (inputs.import-tree ../../modules/nixos/services)
    inputs.microvm.nixosModules.host
  ];

  # Bootloader.
  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
    # Enable ZFS support
    supportedFilesystems = [ "zfs" ];
    zfs.forceImportRoot = false;

    # Setup qemu so we can run aarch64 binaries
    binfmt.emulatedSystems = [ "aarch64-linux" ];
  };

  # Recommended ZFS services
  services.zfs = {
    autoScrub = {
      # weekly integrity checks
      enable = true;
      interval = "weekly";
    };
    autoSnapshot.enable = true;
    trim.enable = true; # weekly TRIM for SSDs
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  networking = {
    hostId = "2dbce559";
    hostName = "clark";
    networkmanager.enable = true;
    useNetworkd = true;
    nftables.enable = true;

    # Allow SSH unrestricted on Tailscale; rate-limited emergency SSH on LAN only (not microvm bridge)
    firewall = {
      interfaces.tailscale0.allowedTCPPorts = [ 22 ];
      extraInputRules = ''
        iifname "enp2s0" tcp dport 22 ct state new limit rate 5/minute accept
      '';
    };
  };

  # Set your time zone.
  time.timeZone = "Asia/Kolkata";

  services = {
    openssh = {
      enable = true;
      openFirewall = false;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    tailscale.enable = true;
  };

  environment.systemPackages = with pkgs; [
    xclip
    ghostty
    vim
    btop
    git
    rsync
    deploy
    duf
    lsd
    fzf
    inetutils
  ];

  environment.pathsToLink = [ "/share/bash-completion" ];

  age.secrets = {
    acme-cloudflare-sinrohit = {
      file = ../../secrets/acme-cloudflare-sinrohit.age;
      owner = "caddy";
      group = "caddy";
    };
  };

  ## -- Homelab Services -- ##
  homelab = {
    acme.enable = false;
    ente.enable = false;
    vaultwarden.enable = false;
    immich.enable = true;
    forgejo.enable = false;
    forgejo-runners.enable = false;
    nginx.enable = false;
    restic = {
      enable = true;
      immich.remote.enable = true;
      immich.local.enable = false;
    };

    caddy = {
      enable = true;
      cloudflareTokenFile = config.age.secrets.acme-cloudflare-sinrohit.path;
      virtualHosts = {
        "immich.sinrohit.com".extraConfig = ''
          reverse_proxy http://localhost:2283
        '';
        "vault.sinrohit.com".extraConfig = ''
          reverse_proxy http://10.10.0.10:${toString config.homelab.vaultwarden.port}
        '';
        "notes.sinrohit.com".extraConfig = ''
          reverse_proxy http://10.10.0.12:${toString config.homelab.trilium-server.port}
        '';
        # Tailscale-only access to PocketBase Admin UI (/_/)
        "pb-admin.sinrohit.com".extraConfig = ''
          reverse_proxy http://10.20.0.14:${toString config.homelab.pocketbase.port}
        '';
      };
    };
  };

  # Persistent virtiofs share directories for DMZ VMs
  systemd.tmpfiles.rules = [
    "d /var/lib/ingress 0750 root root -"
    "d /var/lib/ingress/ssh 0700 root root -"
    "d /var/lib/pocketbase 0750 root ${toString config.homelab.pocketbase.uid} -"
    "d /var/lib/pocketbase/pb_data 0750 ${toString config.homelab.pocketbase.uid} ${toString config.homelab.pocketbase.uid} -"
  ];

  homelab.microvm-host = {
    enable = true;
    externalInterface = "enp2s0";
    dmz = {
      enable = true;
      egressIps = [ "10.20.0.10" ]; # ingress-vm only
    };
  };

  microvm.vms = {
    vaultwarden-vm = {
      flake = inputs.self;
      autostart = true;
      restartIfChanged = true;
      updateFlake = "github:sinrohit/nixos-config";
    };
    trilium-vm = {
      flake = inputs.self;
      autostart = true;
      restartIfChanged = true;
      updateFlake = "github:sinrohit/nixos-config";
    };
    ingress-vm = {
      flake = inputs.self;
      autostart = true;
      restartIfChanged = true;
      updateFlake = "github:sinrohit/nixos-config";
    };
    pocketbase-vm = {
      flake = inputs.self;
      autostart = true;
      restartIfChanged = true;
      updateFlake = "github:sinrohit/nixos-config";
    };
  };

  system.stateVersion = "25.11";
}
