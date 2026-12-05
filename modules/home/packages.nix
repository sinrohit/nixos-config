{ pkgs, ... }:
{

  programs = {

    # Better `cat`
    bat.enable = true;

    gpg.enable = !pkgs.stdenv.hostPlatform.isDarwin;

    lazygit.enable = true;

    zoxide.enable = true;

    atuin = {
      enable = false;
      settings = {
        show_tabs = false;
        style = "compact";
      };
    };
  };
}
