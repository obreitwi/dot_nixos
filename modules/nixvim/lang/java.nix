{
  lib,
  pkgs,
  config,
  ...
}: {
  options.my.nixvim.lang.java = {
    enable = lib.mkOption {
      default = false;
      type = lib.types.bool;
    };
    disable = lib.mkOption {
      default = false;
      type = lib.types.bool;
    };
  };

  config = lib.mkIf (!config.my.nixvim.lang.java.disable && (config.my.nixvim.lang.all || config.my.nixvim.lang.java.enable)) {
    lsp.servers = {
      jdtls.enable = true;
    };

    plugins.lsp.servers = {
      jdtls.enable = true;
    };

    plugins.jdtls.enable = true;
  };
}
