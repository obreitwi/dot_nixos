# memelint: linter for Simplified Technical English (STE) in prose and code comments.
# - claude: a plugin with a hook that reports the findings in the text claude has just written
# - pi: through pi-lens, see ../pi-coding-agent/pi-lens/README.md
{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.my.memelint;

  hook = pkgs.writeShellApplication {
    name = "memelint-claude-hook";
    runtimeInputs = [pkgs.coreutils pkgs.jq pkgs.memelint];
    text = builtins.readFile ./claude-plugin/hook.sh;
  };

  manifest = (pkgs.formats.json {}).generate "plugin.json" {
    name = "memelint";
    version = "1.0.0";
    description = "Reports Simplified Technical English findings in newly written text";
  };

  hooks = (pkgs.formats.json {}).generate "hooks.json" {
    hooks.PostToolUse = [
      {
        matcher = "Edit|Write";
        hooks = [
          {
            type = "command";
            command = "${hook}/bin/memelint-claude-hook";
            timeout = 10;
          }
        ];
      }
    ];
  };

  claude-plugin = pkgs.runCommandLocal "memelint-claude-plugin" {} ''
    install -Dm444 ${manifest} "$out/.claude-plugin/plugin.json"
    install -Dm444 ${hooks} "$out/hooks/hooks.json"
  '';
in {
  options.my.memelint = {
    enable = lib.mkOption {
      default = config.my.pi-coding-agent.enable || config.my.claude.enable;
      defaultText = lib.literalExpression "config.my.pi-coding-agent.enable || config.my.claude.enable";
      type = lib.types.bool;
    };
    claude.enable = lib.mkOption {
      default = config.my.claude.enable;
      defaultText = lib.literalExpression "config.my.claude.enable";
      type = lib.types.bool;
      description = "Report memelint findings in newly written text to claude.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [pkgs.memelint];

    ## claude loads a plugin in its skills directory without a change to its settings.json
    home.file = lib.mkIf cfg.claude.enable {
      ".claude/skills/memelint".source = claude-plugin;
    };
  };
}
