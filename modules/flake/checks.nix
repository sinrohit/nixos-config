{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        router-test = import ../../tests/router.nix { inherit pkgs; };
        dmz-test = import ../../tests/dmz.nix { inherit pkgs; };
      };
    };

  flake.checks = {
    aarch64-linux = {
      ema = self.nixosConfigurations.ema.config.system.build.toplevel;
      enigma = self.nixosConfigurations.enigma.config.system.build.toplevel;
      pi = self.nixosConfigurations.pi.config.system.build.toplevel;
    };

    x86_64-linux = {
      atlas = self.nixosConfigurations.atlas.config.system.build.toplevel;
      clark = self.nixosConfigurations.clark.config.system.build.toplevel;
    };

    aarch64-darwin.zion = self.darwinConfigurations.zion.config.system.build.toplevel;
  };
}
