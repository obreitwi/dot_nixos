{
  lib,
  writeShellApplication,
  jq,
  # the supported agents: part of the image and offered as command
  agents ? ["pi" "claude"],
}:
writeShellApplication {
  name = "agent-container";
  runtimeInputs = [jq];
  # docker, aws, gh and git are taken from the host PATH
  text = ''
    agents=(${lib.escapeShellArgs agents})

    ${builtins.readFile ./agent-container.sh}
  '';
}
