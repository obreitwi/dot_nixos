# home-manager config baked into the agent-base docker image (see docker/agent-base).
# flake.nix enables the agents (my.pi-coding-agent.enable, my.claude.enable) for each variant of the image.
{
  config,
  lib,
  pkgs,
  ...
}: let
  skillsDir = ".claude/skills/";
in {
  imports = [
    ../../modules/home/agent-skills
    ../../modules/home/claude-code.nix
    ../../modules/home/memelint
    ../../modules/home/pi-coding-agent
  ];

  home.username = "agent";
  home.homeDirectory = "/home/agent";
  home.stateVersion = "23.11";

  # available to every agent (pi gets git via its wrapper as well)
  home.packages =
    [
      pkgs.gh
      pkgs.git

      # basic utilities (the base image ships only a few)
      pkgs.bzip2
      pkgs.coreutils
      pkgs.diffutils
      pkgs.fd
      pkgs.file
      pkgs.findutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
      pkgs.less
      pkgs.patch
      pkgs.procps
      pkgs.ripgrep
      pkgs.which

      # unzip utils disabled because not necessary for development work
      #pkgs.gnutar
      #pkgs.gzip
      #pkgs.unzip
      #pkgs.xz
      #pkgs.zip

      # development
      pkgs.ast-grep
      pkgs.nodejs
      pkgs.shellcheck
    ]
    ++ import ../../modules/home/agent-dev-packages.nix pkgs
    # agent-container does not mount host skills with these names over those of the image
    ++ lib.optional config.my.claude.enable (pkgs.writeTextDir "share/claude-skill-names"
      (lib.concatLines (map (lib.removePrefix skillsDir)
          (lib.filter (lib.hasPrefix skillsDir) (lib.attrNames config.home.file)))));

  my.pi-coding-agent = {
    bedrock.enable = true;
    devPackages = false; # in home.packages, for every agent
    inContainer = true;
  };

  # the jdk of the dev packages: its keytool builds the CA truststore (ca-env.sh)
  home.sessionVariables.JAVA_HOME = pkgs.jdk.home;

  # shells from `docker exec` (e.g. VS Code devcontainer) skip the entrypoint
  programs.bash = {
    enable = true;
    bashrcExtra = ''
      . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
      . /opt/agent-base/ca-env.sh
      . /opt/agent-base/gradle-env.sh
    '';
    profileExtra = ''
      . /opt/agent-base/ca-env.sh
      . /opt/agent-base/gradle-env.sh
    '';
  };
}
