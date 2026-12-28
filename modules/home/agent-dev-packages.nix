# Development tools for coding agents: on the PATH of pi (my.pi-coding-agent.devPackages) and, for every agent, in the
# agent-base image (system/home-manager/agent-base.nix).
pkgs: let
  yq-go = pkgs.symlinkJoin {
    name = "yg-go-renamed";
    paths = [pkgs.yq-go];
    postBuild = ''
      mv "$out/bin/yq" "$out/bin/yq-go"
    '';
  };

  ## runs the real detekt. Do not add pkgs.detekt as well: it has the same binary name and would hide this one.
  pi-lens-detekt = pkgs.writeShellApplication {
    name = "detekt";
    text = builtins.readFile ./pi-coding-agent/pi-lens/detekt;
    runtimeInputs = [pkgs.detekt];
  };
in [
  # backend START
  pkgs.kotlin-lsp

  pkgs.gradle
  pkgs.jdk
  pkgs.kotlin
  pi-lens-detekt
  pkgs.maven
  pkgs.typst
  pkgs.typstyle

  pkgs.tree-sitter

  pkgs.openapi-generator-cli

  pkgs.asciidoc
  pkgs.asciidoctor

  pkgs.tinymist

  # dependencies
  pkgs.python3
  pkgs.wdiff
  #pkgs.xidel # build issues

  yq-go
  # backend END
]
