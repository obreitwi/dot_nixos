{
  pkgs,
  config,
  ...
}: {
  home.packages =
    [
      # nix helper
      pkgs.nh
      pkgs.nix-output-monitor
      pkgs.nix-tree
      pkgs.nixVersions.nix_2_34
      pkgs.nurl
      # pkgs.dix # not building atm
      pkgs.nvd
      pkgs.tack # replacement for flake inputs

      # base setup
      pkgs.bashInteractive
      pkgs.coreutils-full
      pkgs.delta
      pkgs.gawk
      pkgs.gnused
      pkgs.killall
      pkgs.ripgrep
      pkgs.ugrep

      # json tools
      pkgs.jq
      pkgs.ijq
      pkgs.jo

      # nicer shell scripts
      pkgs.gum

      pkgs.dua
      pkgs.entr
      pkgs.viddy
      pkgs.zoxide
    ]
    ++ (
      if (!config.my.isMacOS)
      then [pkgs.inotify-tools]
      else []
    );
}
