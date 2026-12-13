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
    ../../modules/nixos/services/auto-suspend.nix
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

    interfaces.eno1.wakeOnLan.enable = true;

    networkmanager = {
      enable = true;
      # 64 = NM_SETTING_WIRED_WAKE_ON_LAN_MAGIC (keeps WoL enabled when NM manages eno1)
      settings.connection."ethernet.wake-on-lan" = 64;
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

  # Re-arm Wake-on-LAN before suspending in case the NIC driver or NetworkManager resets it
  powerManagement.powerDownCommands = ''
    ${pkgs.ethtool}/bin/ethtool -s eno1 wol g || true
  '';

  homelab.autoSuspend = {
    enable = true;
    idleMinutes = 10;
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
    ethtool
    deploy
  ];

  system.stateVersion = "26.11";
}
