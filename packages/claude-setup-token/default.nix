{
  writeShellApplication,
  coreutils,
}:
writeShellApplication {
  name = "claude-setup-token";
  runtimeInputs = [coreutils];
  # claude is taken from the host PATH
  text = builtins.readFile ./claude-setup-token.sh;
}
