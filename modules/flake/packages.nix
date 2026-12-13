{
  perSystem =
    {
      pkgs,
      ...
    }:
    {
      packages = {
        inherit (pkgs) deploy wake-atlas;
      };
    };
}
