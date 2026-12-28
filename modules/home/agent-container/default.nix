# agent-container: runs coding agents in a docker container (packages/agent-container, docker/agent-base).
# The enabled agents decide what `agent-container build` puts into the image and which commands the wrapper offers.
{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.my.agent-container;

  agents = lib.optional cfg.pi.enable "pi" ++ lib.optional cfg.claude.enable "claude";
in {
  options.my.agent-container = {
    enable = lib.mkOption {
      default = false;
      type = lib.types.bool;
    };
    pi.enable = lib.mkOption {
      default = config.my.pi-coding-agent.enable;
      defaultText = lib.literalExpression "config.my.pi-coding-agent.enable";
      type = lib.types.bool;
      description = "Support pi in agent-container (rebuild the image after a change).";
    };
    claude.enable = lib.mkOption {
      default = config.my.claude.enable;
      defaultText = lib.literalExpression "config.my.claude.enable";
      type = lib.types.bool;
      description = "Support claude in agent-container (rebuild the image after a change).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = agents != [];
        message = "my.agent-container.enable needs an agent: enable my.agent-container.pi or my.agent-container.claude.";
      }
    ];

    home.packages =
      [
        (pkgs.agent-container.override {inherit agents;})
      ]
      ++ lib.optionals cfg.claude.enable [
        pkgs.claude-setup-token # subscription login for agent-container
      ];
  };
}
