#!/bin/sh
# Root part of the agent-base image build: build the home-manager config of the
# container, create the agent user and link its home.
set -eu

# the flake output with the home-manager config of the agents
case "$AGENTS" in
  "pi claude") output=agent-base-home ;;
  pi | claude) output="agent-base-home-$AGENTS" ;;
  *)
    echo "build-root.sh: unknown AGENTS '$AGENTS' (expected 'pi claude', 'pi' or 'claude')" >&2
    exit 1
    ;;
esac

# /nix-cache is a docker build cache mount that outlives single builds: a
# signed local binary cache, so a rebuild does not fetch or compile again.
cache=/nix-cache
key="$cache/signing-key.sec"
if [ ! -f "$key" ]; then
  nix key generate-secret --key-name agent-base-cache >"$key"
fi
pub="$(nix key convert-secret-to-public <"$key")"

system="$(uname -m)-linux"
# Materialize the patched trees of pinned inputs (tack materialize without tack):
# the flake only fetches them from the store by their locked narHash.
# Pins in excluded_pins are dropped first: _patched fetches the source of every
# pin (to look for nested .tack projects), and these are private and not used
# by the image.
excluded_pins="revcli"
tack_dir=/tmp/tack
cp -r /src/.tack "$tack_dir"
skip=""
while IFS= read -r line; do
  case "$line" in
    "["*)
      skip=""
      for pin in $excluded_pins; do
        case "$line" in
          "[inputs.$pin]"* | "[inputs.$pin."*) skip=1 ;;
        esac
      done
      ;;
  esac
  [ -n "$skip" ] || printf '%s\n' "$line"
done </src/.tack/pins.toml >"$tack_dir/pins.toml"
nix-build --no-out-link \
  --option extra-substituters "file://$cache" \
  --option extra-trusted-public-keys "$pub" \
  "$tack_dir" -A _patched
rm -rf "$tack_dir"

nix build --print-build-logs --no-write-lock-file \
  --option extra-substituters "file://$cache" \
  --option extra-trusted-public-keys "$pub" \
  -o /opt/agent-base/home "path:/src#packages.${system}.${output}"

# keep build-time paths (nixpkgs sources, toolchains) in the cache as well;
# parallel-compression: zstd on all cores instead of one thread per path
nix copy --all --to "file://$cache?compression=zstd&parallel-compression=true&secret-key=$key"

if ! grep -q "^[^:]*:[^:]*:${AGENT_GID}:" /etc/group; then
  echo "agent:x:${AGENT_GID}:" >>/etc/group
fi
echo "agent:x:${AGENT_UID}:${AGENT_GID}:coding agent:/home/agent:/nix/var/nix/profiles/default/bin/bash" >>/etc/passwd

home=/home/agent
hm="$(readlink -f /opt/agent-base/home)"
# ~/.claude: else docker creates it root-owned for the ~/.claude/projects mount.
# ~/.gradle: mount point of the Gradle volume (agent-owned, which a new volume inherits).
mkdir -p "$home" "$home/.claude" "$home/.gradle"
cp -rsT "$(readlink -f "$hm/home-files")" "$home"
find "$home" -type d -exec chmod u+w {} + # copied dirs inherit store permissions
ln -s "$(readlink -f "$hm/home-path")" "$home/.nix-profile"
chown -hR "${AGENT_UID}:${AGENT_GID}" "$home"

nix-collect-garbage
