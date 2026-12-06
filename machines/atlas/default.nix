{
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    inputs.agenix.nixosModules.default
    inputs.rex.nixosModules.default
  ];

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
    tmp.cleanOnBoot = true;
  };

  networking = {
    hostName = "atlas";
    useDHCP = false;
    nftables.enable = true;

    networkmanager = {
      enable = true;
      unmanaged = [
        "interface-name:cni*"
        "interface-name:flannel*"
        "interface-name:cali*"
        "interface-name:veth*"
      ];
    };

    firewall = {
      interfaces.tailscale0.allowedTCPPorts = [ 22 ];
      extraInputRules = ''
        iifname { "eno1", "wlp0s20f0u5" } tcp dport 22 ct state new limit rate 5/minute accept
      '';
    };
  };

  time.timeZone = "Asia/Kolkata";

  services = {
    openssh = {
      enable = true;
      openFirewall = false;
    };

    tailscale.enable = true;
    fwupd.enable = true;

    journald.settings.Journal = {
      SystemMaxUse = "500M";
      MaxRetentionSec = "7day";
    };

    rex.enable = true;
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  users.users.rohit = {
    extraGroups = [ "rex" ];
  };

  environment.systemPackages = with pkgs; [
    vim
    btop
    git
    rsync
    curl
    jq
    duf
    deploy
  ];

  system.stateVersion = "26.11";
}
