{ self, ... }:
{
  flake = {
    nixosConfigurations = {
      atlas = self.mkSystem.nixOS "atlas" { };
      clark = self.mkSystem.nixOS "clark" { };
      ema = self.mkSystem.nixOS "ema" { withHomeManager = true; };
      enigma = self.mkSystem.nixOS "enigma" { withHomeManager = true; };
      pi = self.mkSystem.nixOS "pi" { };
      vaultwarden-vm = self.mkSystem.nixOS "vaultwarden-vm" { };
      trilium-vm = self.mkSystem.nixOS "trilium-vm" { };
      ingress-vm = self.mkSystem.nixOS "ingress-vm" { };
      pocketbase-vm = self.mkSystem.nixOS "pocketbase-vm" { };
      #riscv = self.mkSystem.nixOS "riscv" { };
    };

    darwinConfigurations.zion = self.mkSystem.macOS "zion" { withHomeManager = true; };

  };
}
