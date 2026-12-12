{
  config,
  lib,
  ...
}:

let
  cfg = config.homelab.cloudflare-tunnel;
in
{
  options.homelab.cloudflare-tunnel = {
    enable = lib.mkEnableOption "cloudflared tunnel (routes managed in Cloudflare Zero Trust Dashboard)";

    tunnelName = lib.mkOption {
      type = lib.types.str;
      description = "Name of the Cloudflare tunnel matching the credentials file";
      example = "clark";
    };
  };

  config = lib.mkIf cfg.enable {
    age.secrets.cloudflare-tunnel.file = ../../../secrets/cloudflare-tunnel.age;

    services.cloudflared = {
      enable = true;
      tunnels.${cfg.tunnelName} = {
        default = "http_status:404";
        credentialsFile = config.age.secrets.cloudflare-tunnel.path;
      };
    };
  };
}
