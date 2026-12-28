{
  config,
  lib,
  pkgs,
  ...
}: {
  options.my.claude.enable = lib.mkOption {
    default = false;
    type = lib.types.bool;
  };

  config = lib.mkIf config.my.claude.enable {
    home.packages = with pkgs; [
      claude-code
    ];
  };
}
