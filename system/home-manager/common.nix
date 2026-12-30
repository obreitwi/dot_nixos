# common configurations in home manager for both nixos and standalone
{
  hostname,
  pkgs,
  lib,
  ...
}: let
  isDesktop = builtins.elem hostname [
    "dimir"
    "mimir"
    "minir"
    "mucku"
  ];

  hasXmonad = builtins.elem hostname [];
  isWork = builtins.elem hostname ["mimir" "minir"];
in {
  imports = [
    ../../modules/home
  ];

  my.isMacOS = pkgs.stdenv.hostPlatform.isDarwin;

  programs.home-manager.enable = true;
  programs.nix-index.enable = true;
  programs.nix-index.enableZshIntegration = false;

  my.chrome.utils = isWork;

  my.azure.enable = isWork && false; # currently not needed (& broken)

  my.go.enable = isWork;

  my.gnupg.enable = isDesktop;

  my.gui = {
    enable = isDesktop;
    stylix.enable = lib.mkDefault isDesktop;

    keepass.enable = builtins.elem hostname ["dimir" "mucku" "gentian"];

    hyprland.enable = builtins.elem hostname ["dimir" "minir" "mucku"];

    nextcloud.enable = builtins.elem hostname ["dimir" "mucku"];
    redshift.enable = isDesktop;
    slock.enable = false;
    x11base.enable = builtins.elem hostname [
      "mimir"
      "minir"
      "mucku"
    ];
    xmobar.enable = hasXmonad;
    xmonad.enable = hasXmonad;

    hyprland.timeout = {
      lock =
        {
          mucku = 0;
        }.${
          hostname
        } or 300;
    };
  };

  my.latex.enable = builtins.elem hostname ["mucku"];
  my.libreoffice.enable = builtins.elem hostname ["mucku"];
  my.revcli.enable = isWork;
  my.revcli.sync-job = isWork;
  my.terraform.enable = isWork;
  my.wrepson.enable = isDesktop;

  my.work.enable = isWork;

  my.agent-container.enable = lib.mkDefault (builtins.elem hostname ["minir"]);
  my.claude.enable = lib.mkDefault (builtins.elem hostname ["minir"]);
  my.pi-coding-agent.enable = builtins.elem hostname ["minir"];
}
