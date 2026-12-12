{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:
{

  imports = [
    inputs.agenix.nixosModules.default
    (inputs.import-tree ../../modules/nixos/router)
    ../../modules/nixos/services/beszel.nix
  ];

  boot = {
    kernelPackages = pkgs.linuxPackages;

    # Fix bcmgenet EEE bug that causes TX queue deadlock under load
    # https://github.com/openwrt/openwrt/issues/16077#issuecomment-2272967079
    kernelParams = [ "bcmgenet.eee=0" ];

    initrd.availableKernelModules = [
      "xhci_pci"
      "usbhid"
      "usb_storage"
    ];

    loader = {
      grub.enable = false;
      generic-extlinux-compatible.enable = true;
    };
  };

  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/NIXOS_SD";
      fsType = "ext4";
      options = [ "noatime" ];
    };
  };

  networking.hostName = "pi";

  time.timeZone = "Asia/Kolkata";

  environment.systemPackages = with pkgs; [
    git
    btop
  ];

  nixpkgs.hostPlatform = "aarch64-linux";

  nix.settings = {
    trusted-users = [
      "root"
      "@wheel"
    ];

    # Do not trust third-party binary caches on the internet-facing router
    extra-substituters = lib.mkForce [ ];
    extra-trusted-public-keys = lib.mkForce [ ];
  };

  services = {
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    tailscale = {
      enable = true;
      useRoutingFeatures = "server";
      extraSetFlags = [ "--advertise-exit-node" ];
    };
  };

  # Allow unfree packages
  nixpkgs.config = {
    allowUnfree = true;
  };

  nix.gc.automatic = true;

  hardware.enableRedistributableFirmware = true;

  ## -- Router Configs Start -- ##
  homelab.router = {
    network = {
      enable = true;
      wan.macAddress = "00:e0:4c:2e:54:50";
      lan.macAddress = "d8:3a:dd:aa:90:7f";
      lan.staticLeases = [
        {
          MACAddress = "b8:85:84:9a:5d:12";
          Address = "10.0.0.10";
        }
      ];
    };

    dns.enable = true; # brings up both Unbound + AdGuard together

    firewall.enable = true;

    security = {
      enable = true;
      disableIPv6 = true;
    };
  };

  ## -- Router Configs Ends -- ##

  age.secrets.beszel-agent.file = ../../secrets/beszel-agent.age;

  homelab.beszel.agent = {
    enable = true;
    # Binds :45876; router nftables allows tailscale0 only and drops lan0 & wan0
    listen = "";
    environmentFile = config.age.secrets.beszel-agent.path;
  };

  system.stateVersion = "23.11";
}
