{
  hostname ? null,
  ...
}: {
  my.nixvim = {
    lang.all = builtins.elem hostname ["dimir" "mimir" "minir" "mucku"];
    lang.tex.disable = !builtins.elem hostname ["mucku"];
    lang.java.disable = !builtins.elem hostname ["dimir" "mucku"];
    lsp.common = builtins.elem hostname ["mimir" "minir" "mucku"];
    neorg.enable = builtins.elem hostname ["mimir" "minir" "dimir"];
    silicon.enable = builtins.elem hostname ["mimir" "minir" "mucku" "dimir"];
  };
  clipboard.providers.xclip.enable = builtins.elem hostname ["mucku" "generic-linux"];
}
