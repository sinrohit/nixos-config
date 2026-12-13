{ inputs }:
/*
  This contains various packages we want to overlay. Note that the
  other ".nix" files in this directory are automatically loaded.
*/
final: prev:
let
  inherit (prev.stdenv.hostPlatform) system;
  unstable = inputs.nixpkgs-unstable.legacyPackages.${system};
in
{
  xmobar-custom = final.callPackage ../pkgs/xmobar { };
  deploy = final.callPackage ../pkgs/deploy { };
  wake-atlas = final.callPackage ../pkgs/wake-atlas { };
  # gh CLI on stable has bugs, and we want the latest versions of these packages.
  inherit (unstable)
    gh
    nushell
    nixfmt-tree
    nixfmt
    rust-analyzer
    immich
    trilium-server
    ;
  st = inputs.st.packages.${system}.st-snazzy;
  neovim = inputs.neovim.packages.${system}.default;
}
