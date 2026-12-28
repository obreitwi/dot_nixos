# The skills of this repo, for every enabled agent. pi takes the directory as a whole (settings.skills in
# ../pi-coding-agent).
{
  lib,
  config,
  ...
}: let
  skillNames = builtins.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./skills));
in {
  config = lib.mkIf config.my.claude.enable {
    ## one link per skill, so unmanaged skills can live next to them
    home.file = lib.listToAttrs (map (name: {
        name = ".claude/skills/${name}";
        value.source = ./skills + "/${name}";
      })
      skillNames);
  };
}
