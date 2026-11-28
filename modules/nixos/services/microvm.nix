{ config, lib, ... }:

let
  cfg = config.homelab.microvm-host;
in
{
  options.homelab.microvm-host = {
    enable = lib.mkEnableOption "microVM host bridge and NAT";

    bridgeAddress = lib.mkOption {
      type = lib.types.str;
      default = "10.10.0.1/24";
      description = "IP/prefix assigned to the microvm bridge on this host";
    };

    externalInterface = lib.mkOption {
      type = lib.types.str;
      default = "eno1";
      description = "Uplink interface NAT traffic is masqueraded through (only used when enableNat = true)";
    };

    enableNat = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to NAT outbound traffic from microVMs to LAN/internet (disabled by default for isolation)";
    };

  };

  config = lib.mkIf cfg.enable {
    # Prevent NetworkManager from interfering with systemd-networkd bridge/TAP interfaces
    networking.networkmanager.unmanaged = [
      "interface-name:microvm"
      "interface-name:vm-*"
    ];

    # Bridge that all VM TAP interfaces join
    systemd.network = {
      netdevs."10-microvm".netdevConfig = {
        Kind = "bridge";
        Name = "microvm";
      };
      networks = {
        "10-microvm" = {
          matchConfig.Name = "microvm";
          addresses = [ { Address = cfg.bridgeAddress; } ];
          networkConfig.ConfigureWithoutCarrier = true;
        };
        # Any TAP interface the microvm systemd services create gets bridged
        # Isolated = true blocks L2 VM-to-VM traffic on the bridge (VMs can only reach the host)
        "11-microvm-tap" = {
          matchConfig.Name = "vm-*";
          networkConfig.Bridge = "microvm";
          bridgeConfig.Isolated = true;
        };
      };
    };

    # Optional NAT for outbound VM traffic (disabled by default so VMs cannot reach LAN or internet)
    networking.nat = lib.mkIf cfg.enableNat {
      enable = true;
      internalInterfaces = [ "microvm" ];
      inherit (cfg) externalInterface;
    };
  };
}
