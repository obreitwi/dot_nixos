{
  lib,
  config,
  pkgs,
  ...
}: let
  yq-go = pkgs.symlinkJoin {
    name = "yg-go-renamed";
    paths = [pkgs.yq-go];
    postBuild = ''
      mv "$out/bin/yq" "$out/bin/yq-go"
    '';
  };

  pi-lens-detekt = pkgs.writeShellApplication {
    name = "detekt";
    text = builtins.readFile ./pi-lens/detekt;
    runtimeInputs = [pkgs.detekt];
  };

  cfg = config.my.pi-coding-agent;

  ## pinned pi extensions of the container (built by nix, see pi-extensions/default.nix)
  pi-extensions = import ./pi-extensions pkgs;

  ## global pi extensions of this repo (auto-discovered in ~/.pi/agent/extensions/*/index.ts);
  ## tests: node --test modules/home/pi-coding-agent/extensions/auto-exit/*.test.mjs
  localExtensions = ["auto-exit"];

  ## the skills of this repo, for claude (pi takes the directory as a whole)
  skillNames = builtins.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./skills));

  ## memelint has no LSP mode: efm-langserver turns its output into (error)
  ## diagnostics (see pi-lens/README.md). "=" applies to every languageId;
  ## memelint itself decides what to lint in a file.
  efmMemelintConfig = (pkgs.formats.yaml {}).generate "efm-memelint.yaml" {
    version = 2;
    languages."=" = [
      {
        lint-command = "${pkgs.memelint}/bin/memelint check \${INPUT}";
        lint-stdin = false;
        lint-ignore-exit-code = true;
        lint-after-open = true;
        lint-formats = ["%f:%l:%c: error: %m" "%f:%l:%c: warning: %m"];
        lint-severity = 1; # error: pi-lens only surfaces errors to the agent
        lint-source = "memelint";
      }
    ];
  };

  ## code/config files memelint lints comments in (markdown is handled by the
  ## marksman wrapper below, as marksman is the primary server there)
  memelintExtensions = [
    ".py"
    ".pyi"
    ".kt"
    ".kts"
    ".java"
    ".scala"
    ".nix"
    ".rs"
    ".go"
    ".c"
    ".h"
    ".cc"
    ".cpp"
    ".hpp"
    ".cs"
    ".js"
    ".jsx"
    ".mjs"
    ".ts"
    ".tsx"
    ".sh"
    ".bash"
    ".zsh"
    ".lua"
    ".rb"
    ".php"
    ".swift"
    ".sql"
    ".toml"
    ".hcl"
    ".css"
  ];

  marksman-memelint = pkgs.writeShellApplication {
    name = "marksman-memelint";
    text = ''
      exec ${pkgs.rassumfrassum}/bin/rass --log-level warn \
        -- ${pkgs.marksman}/bin/marksman server \
        -- ${pkgs.efm-langserver}/bin/efm-langserver -c ${efmMemelintConfig}
    '';
  };
in {
  options.my.pi-coding-agent = {
    enable = lib.mkOption {default = false;};
    bedrock.enable = lib.mkEnableOption "amazon-bedrock as default provider";
    devPackages = lib.mkOption {
      default = true;
      description = "Add development dependencies (jdk, gradle, …) to pi's PATH.";
    };
    inContainer = lib.mkEnableOption "running inside the agent-base container (no host sandboxing, no agent-container wrapper)";
  };

  config = lib.mkIf cfg.enable {
    home.packages =
      [
        pkgs.memelint # to ensure it is also available locally
        pkgs.socat # needed for sandbox
      ]
      ++ lib.optionals (!cfg.inContainer) ([
          pkgs.agent-container
          pkgs.claude-setup-token # subscription login for agent-container
        ]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
          pkgs.agent-safehouse
        ])
      ## the extension names of the image. agent-container skips or hides host and project extensions with these names.
      ## pi does not load the second of two extensions that register the same flag or tool.
      ++ lib.optionals cfg.inContainer [
        (pkgs.writeTextDir "share/pi-extension-names"
          (lib.concatLines (pi-extensions.extensionNames ++ localExtensions)))
        ## agent-container does not mount host skills with these names over those of the image
        (pkgs.writeTextDir "share/claude-skill-names" (lib.concatLines skillNames))
      ];

    home.file =
      lib.listToAttrs (map (name: {
          name = ".pi/agent/extensions/${name}";
          value.source = ./extensions + "/${name}";
        })
        localExtensions)
      ## one link per skill, so unmanaged skills can live next to them
      // lib.listToAttrs (map (name: {
          name = ".claude/skills/${name}";
          value.source = ./skills + "/${name}";
        })
        skillNames)
      // {
        ## pi-lens global config (replaces a hand-written ~/.pi-lens/config.json)
        ".pi-lens/config.json".source = (pkgs.formats.json {}).generate "pi-lens-config.json" {
          format.enabled = false;
          lsp.serverOverrides.marksman.command = ["${marksman-memelint}/bin/marksman-memelint"];
          lsp.servers.memelint = {
            name = "memelint";
            extensions = memelintExtensions;
            command = "${pkgs.efm-langserver}/bin/efm-langserver";
            args = ["-c" "${efmMemelintConfig}"];
          };
        };
      };

    programs.pi-coding-agent = {
      enable = true;
      extraPackages =
        [
          pkgs.ast-grep
          pkgs.git
          pkgs.memelint
          pkgs.nodejs
          pkgs.shellcheck
        ]
        ++ lib.optionals cfg.devPackages [
          #pkgs.bun
          # einzel-FID START
          pkgs.antiword
          pkgs.catdoc
          pkgs.pandoc
          # einzel-FID END

          # backend START
          pkgs.kotlin-lsp

          pkgs.detekt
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
        ];
      settings =
        {
          theme = "gruvbox-dark-hard";
          ## global skills from this repo (store path); ~/.pi/agent/skills stays
          ## for unmanaged skills (mounted read-only into agent-container)
          skills = ["${./skills}"];
          ## container: pinned and built by nix (no pi-subagents for now);
          ## host: installed and updated by pi
          packages =
            if cfg.inContainer
            then pi-extensions.packages
            else [
              "git:https://github.com/hasit/pi-community-themes" # for theme

              "npm:@zaganjade/pi-usage" # aggregated usage

              "npm:pi-caveman" # caveman
              #"npm:agent-ste" # plain english in output (disabled because it lints everything, not just markdown)

              "npm:pi-fzfp" # fuzzy picker for files
              "npm:pi-lens" # lsp/linter integration
              "npm:pi-sandbox" # sandbox in pi until agent safehouse certificate issues are worked out
              "npm:pi-subagents"
              "npm:pi-vim" # vim mode
              #"npm:pi-mcp-adapter" # mcp support (no provided by default)
            ];
        }
        // lib.optionalAttrs cfg.bedrock.enable {
          defaultProvider = "amazon-bedrock";
          defaultModel = "eu.anthropic.claude-opus-5-5";
          enabledModels = ["eu.anthropic.claude-opus-5-5" "eu.anthropic.claude-sonnet-5-5" "eu.anthropic.claude-haiku-5-5" "eu.anthropic.claude-opus-5" "eu.anthropic.claude-sonnet-5"];
        };
    };
  };
}
