# Build the agent-base docker image (see docker/agent-base in dot_nixos) and
# run a coding agent (pi or claude) in it. default.nix sets agents=(...), the supported agents.

set -Eeuo pipefail
shopt -s inherit_errexit

flake_dir="${NH_FLAKE:-$HOME/git/dot_nixos}"
ca_file="${AGENT_CONTAINER_CA:-$HOME/.local/share/certs/zscaler.cer}"
claude_token_file="$HOME/.config/agent-container/claude-oauth-token"
# where the host's ~/.claude/settings.json is mounted, to be copied to the container's ~/.claude
claude_settings_mount=/run/agent-container/claude-settings.json
pi_dir="$HOME/.pi/agent"
home=/home/agent
# Gradle home of the container: never the host's ~/.gradle (host Gradle runs its init.d scripts and reads its properties)
gradle_volume="agent-base-gradle"

usage() {
  cat <<EOF
Usage:
  agent-container build [--uid N] [--gid N] [docker-build-args...]
  agent-container pi|claude|inspect [--image IMG] [--network NET]
                            [--mount PATH[:ro]]... [--no-host-extensions] [--] [args...]
  agent-container prune-cache [docker-buildx-prune-args...]
  agent-container -h|--help

Enabled agents: ${agents[*]} (home-manager: my.agent-container.{pi,claude}.enable;
run 'agent-container build' after a change)

Commands:
  build               Build agent-base:latest with the enabled agents from
                      \$NH_FLAKE (now: $flake_dir).
                      If it times out or runs out of disk space, give the
                      docker VM more resources, e.g. colima stop &&
                      colima start --cpu 8 --memory 16 --disk 100.
  pi                  Run pi in the current directory (mounted at the same path),
                      with ~/.pi/agent state mounted. The host extensions of
                      ~/.pi/agent/extensions are mounted read-only, except
                      those with the name of an extension in the container
                      (warning). The image's extensions hide those of the same
                      name in .pi/extensions.
  claude              Run claude in the current directory, with an Anthropic
                      subscription or via Bedrock (see Claude login). Only the
                      Claude token, AWS credentials, the CA, GitHub token,
                      git author and the user settings are passed in, and
                      ~/.claude/projects (sessions) mounted. User settings:
                      a copy of ~/.claude/settings.json (changes are lost on
                      exit), and read-only CLAUDE.md, keybindings.json,
                      agents, commands, hooks, output-styles, rules, skills.
                      The image's skills win over host and project skills of
                      the same name.
  (all agents)        The named volume $gradle_volume is the Gradle home;
                      the host ~/.gradle/caches/modules-2 is mounted read-only
                      as dependency cache (GRADLE_RO_DEP_CACHE).
  inspect             Run bash in the current directory, set up as for every
                      enabled agent (e.g. to check the environment).
  prune-cache         Remove the nix build cache of the image (cache mounts;
                      the next build starts from zero). E.g. -f: no prompt.

Build options:
  --uid N             uid of the agent user (default: $(id -u))
  --gid N             gid of the agent user (default: $(id -g))

Run options:
  --image IMG         Image to run (default: agent-base:latest)
  --network NET       Docker network to attach to
  --mount PATH[:ro]   Also mount PATH at the same path (read-only with :ro);
                      repeatable. The current directory is always mounted,
                      and the git common dir of a worktree as well.
  --no-host-extensions
                      Do not mount the host pi extensions (pi, inspect)
  --                  Pass all remaining arguments to the agent (or bash)

Claude login (first match wins):
  1. CLAUDE_CODE_USE_BEDROCK=1: Bedrock
  2. CLAUDE_CODE_OAUTH_TOKEN, else the file
     $claude_token_file:
     Anthropic subscription. Run 'claude-setup-token' once on the host to
     create the token (valid for one year) and save it in that file. The
     login of the host claude is not used.
  3. AWS_PROFILE, AWS_ACCESS_KEY_ID or AWS_BEARER_TOKEN_BEDROCK: Bedrock

Environment:
  NH_FLAKE            dot_nixos checkout (build context)
  AGENT_CONTAINER_CA  Corporate CA, read-only mount (now: $ca_file)
  AWS_*               Forwarded to the container; AWS_PROFILE is resolved to
                      credentials via 'aws configure export-credentials'
  ANTHROPIC_*MODEL    Forwarded for claude (model selection)
  AGENT_CONTAINER_PROXY
                      HTTP(S) proxy of the host, host:port (default:
                      127.0.0.1:8888 if it listens; empty: no proxy).
                      A loopback host is reached via host.docker.internal.
  GH_TOKEN, GH_ENTERPRISE_TOKEN, GH_HOST
                      Forwarded; without a token, it comes from
                      'gh auth token' for \$GH_HOST, else for the one host
                      that 'gh auth status' reports as logged in
  GIT_{AUTHOR,COMMITTER}_{NAME,EMAIL}
                      Forwarded; default: git config user.name/user.email
EOF
}

die() {
  echo "agent-container: $*" >&2
  exit 1
}

# is the agent enabled in the home-manager config?
agent_enabled() {
  [[ " ${agents[*]} " == *" $1 "* ]]
}

# the agents in the image
image_agents() {
  local in_image
  # no label: built before the label existed, with every agent. No image: docker run reports it.
  in_image="$(docker image inspect --format '{{index .Config.Labels "agent-base.agents"}}' "$1" 2>/dev/null || true)"
  case "$in_image" in
    "" | "<no value>") echo "pi claude" ;;
    *) echo "$in_image" ;;
  esac
}

# Fail if the image was built without the agent. inspect: set up only the agents in the image.
check_image_agents() {
  local image="$1" command="$2" in_image agent available=()
  in_image="$(image_agents "$image")"
  for agent in "${agents[@]}"; do
    if [[ " $in_image " == *" $agent "* ]]; then
      available+=("$agent")
    elif [ "$command" = "$agent" ]; then
      die "$image was built without $agent (only: $in_image), rebuild it with 'agent-container build'"
    elif [ "$command" = inspect ]; then
      echo "agent-container: $image was built without $agent, not set up" >&2
    fi
  done
  agents=("${available[@]}")
}

require_docker() {
  command -v docker >/dev/null || die "docker not found in PATH"
  docker info >/dev/null 2>&1 || die "docker daemon not reachable (is colima running?)"
}

# docker run arguments, filled by the functions below
args=()

# forward every given variable that is set
forward_env() {
  local var
  for var in "$@"; do
    if [ -n "${!var:-}" ]; then
      args+=(-e "$var")
    fi
  done
}

cmd_build() {
  local uid gid
  uid="$(id -u)"
  gid="$(id -g)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --update-extensions) die "removed: update the pinned pi extensions with 'nix run .#update-pi-extensions'" ;;
      --uid) uid="$2"; shift 2 ;;
      --gid) gid="$2"; shift 2 ;;
      -h | --help) usage; exit 0 ;;
      *) break ;;
    esac
  done
  require_docker

  local secret=()
  if [ -r "$ca_file" ]; then
    secret=(--secret "id=ca,src=$ca_file")
  fi

  exec docker build \
    --build-arg "AGENT_UID=$uid" \
    --build-arg "AGENT_GID=$gid" \
    --build-arg "AGENTS=${agents[*]}" \
    "${secret[@]}" \
    -t agent-base:latest \
    -f "$flake_dir/docker/agent-base/Dockerfile" \
    "$@" \
    "$flake_dir"
}

cmd_prune-cache() {
  case "${1:-}" in
    -h | --help) usage; exit 0 ;;
  esac
  require_docker
  # `docker build` uses the builder of the current context, so prune that one
  exec docker buildx prune --builder "$(docker context show)" \
    --filter type=exec.cachemount --filter description~=agent-base-nix "$@"
}

# HTTP(S) proxy of the host (e.g. a local proxy that decides per host whether
# to use the corporate proxy)
proxy_args() {
  local proxy
  if [ -n "${AGENT_CONTAINER_PROXY+set}" ]; then
    proxy="$AGENT_CONTAINER_PROXY"
  elif (: </dev/tcp/127.0.0.1/8888) 2>/dev/null; then
    proxy=127.0.0.1:8888
  else
    return 0
  fi
  [ -n "$proxy" ] || return 0
  proxy="${proxy#http://}"
  case "$proxy" in
    127.0.0.1:* | localhost:*) proxy="host.docker.internal:${proxy#*:}" ;;
  esac
  local var
  for var in HTTP_PROXY HTTPS_PROXY http_proxy https_proxy; do
    args+=(-e "$var=http://$proxy")
  done
  args+=(-e "NO_PROXY=localhost,127.0.0.1" -e "no_proxy=localhost,127.0.0.1")
}

# GitHub token and git identity of the host
github_git_args() {
  if [ -z "${GH_TOKEN:-}${GH_ENTERPRISE_TOKEN:-}" ] && command -v gh >/dev/null; then
    local host="${GH_HOST:-}"
    if [ -z "$host" ]; then
      # hosts with an active account, as reported by gh itself
      local hosts
      hosts="$(gh auth status --json hosts 2>/dev/null | jq -r '.hosts | to_entries[] | select(any(.value[]; .active)) | .key')"
      case "$(printf '%s' "$hosts" | grep -c .)" in
        0) echo "agent-container: gh is not logged in to any host, no GitHub token passed" >&2 ;;
        1) host="$hosts" ;;
        *) die "gh is logged in to several hosts ($(echo "$hosts" | paste -sd, -)), select one via GH_HOST" ;;
      esac
    fi
    if [ -n "$host" ]; then
      local token
      token="$(gh auth token --hostname "$host")" || die "gh has no token for $host (gh auth login -h $host)"
      export GH_HOST="$host"
      # gh reads GH_TOKEN for github.com, GH_ENTERPRISE_TOKEN for enterprise hosts
      case "$host" in
        github.com | *.ghe.com) export GH_TOKEN="$token" ;;
        *) export GH_ENTERPRISE_TOKEN="$token" ;;
      esac
    fi
  fi
  forward_env GH_TOKEN GH_ENTERPRISE_TOKEN GH_HOST
  # git over https authenticates with the forwarded token
  args+=(
    -e GIT_CONFIG_COUNT=1
    -e "GIT_CONFIG_KEY_0=credential.https://${GH_HOST:-github.com}.helper"
    -e "GIT_CONFIG_VALUE_0=!gh auth git-credential"
  )

  export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-$(git config user.name || true)}"
  export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-$(git config user.email || true)}"
  export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}"
  export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"
  forward_env GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
}

pi_args() {
  # Create the mount sources, else docker creates them as root-owned directories.
  mkdir -p "$pi_dir/sessions" "$pi_dir/skills"
  local f
  for f in auth.json trust.json; do
    if [ ! -e "$pi_dir/$f" ]; then
      (umask 077 && echo '{}' >"$pi_dir/$f")
    fi
  done
  args+=(
    -v "$pi_dir/sessions:$home/.pi/agent/sessions"
    -v "$pi_dir/auth.json:$home/.pi/agent/auth.json"
    -v "$pi_dir/trust.json:$home/.pi/agent/trust.json:ro"
    -v "$pi_dir/skills:$home/.pi/agent/skills:ro"
  )
  # mcp.json holds the global MCP servers. Read-only, like trust.json: host pi starts MCP server commands and
  # trusts directories from them.
  if [ -e "$pi_dir/mcp.json" ]; then
    args+=(-v "$pi_dir/mcp.json:$home/.pi/agent/mcp.json:ro")
  fi
  # optional files
  for f in caveman.json mcp-auth.json; do
    if [ -e "$pi_dir/$f" ]; then
      args+=(-v "$pi_dir/$f:$home/.pi/agent/$f")
    fi
  done
}

# a quoted field of a --mount value (CSV): commas and quotes in paths
csv_field() {
  printf '"%s"' "${1//\"/\"\"}"
}

# mount SRC (symlinks resolved, they may point outside the mounts) read-only at TARGET. --mount, not -v: paths may
# contain ':'
mount_ro() {
  args+=(--mount "type=bind,$(csv_field "source=$(readlink -f "$1")"),$(csv_field "target=$2"),readonly")
}

# a name list of the image (pi extensions or claude skills), one name per line
image_names() {
  docker run --rm --entrypoint cat "$1" "$home/.nix-profile/share/$2" 2>/dev/null
}

image_extension_names() {
  local image="$1"
  if ! image_names "$image" pi-extension-names; then
    # without the image, the docker run of the agent reports the error
    if docker image inspect "$image" >/dev/null 2>&1; then
      echo "agent-container: $image has no list of its pi extensions, so host and project extensions may conflict;" \
        "rebuild it with 'agent-container build'" >&2
    fi
  fi
}

# the name of a pi extension entry: a directory, or a .ts/.js file without its extension; fails for other entries
extension_name() {
  local name="${1##*/}"
  case "$name" in
    .*) return 1 ;;
  esac
  if [ -d "$1" ]; then
    echo "$name"
  elif [ -f "$1" ] && [[ "$name" == *.ts || "$name" == *.js ]]; then
    echo "${name%.*}"
  else
    return 1
  fi
}

# pi extensions by name, first wins: the image (pinned), the project ($PWD/.pi/extensions), the host
# (~/.pi/agent/extensions). pi does not load the second of two extensions that register the same flag or tool.
extension_args() {
  local image="$1" host="$2" name entry
  local -A taken=()
  while IFS= read -r name; do
    [ -z "$name" ] || taken[$name]=1
  done < <(image_extension_names "$image")

  # The $PWD mount cannot exclude a subpath: an empty tmpfs hides a project directory, which pi then skips.
  local hidden=()
  for entry in "$PWD/.pi/extensions"/*; do
    name="$(extension_name "$entry")" || continue
    if [ -z "${taken[$name]+x}" ]; then
      taken[$name]=1
    elif [ -d "$entry" ]; then
      args+=(--mount "type=tmpfs,$(csv_field "destination=$entry")")
      hidden+=("$name")
    else
      echo "agent-container: project pi extension $entry conflicts with the image's $name (a file, cannot be hidden)" >&2
    fi
  done
  if [ ${#hidden[@]} -gt 0 ]; then
    echo "agent-container: the image's pi extensions $(IFS=,; echo "${hidden[*]}") replace those in .pi/extensions" >&2
  fi

  [ "$host" = 1 ] || return 0
  # read-only, one mount per entry: the container cannot change the code that host pi runs
  for entry in "$pi_dir/extensions"/*; do
    if [ -L "$entry" ] && [ ! -e "$entry" ]; then
      echo "agent-container: host pi extension ~/.pi/agent/extensions/${entry##*/} not mounted: dangling symlink" >&2
      continue
    fi
    name="$(extension_name "$entry")" || continue
    if [ -n "${taken[$name]+x}" ]; then
      echo "agent-container: host pi extension ~/.pi/agent/extensions/${entry##*/} not mounted: the container has $name" >&2
      continue
    fi
    taken[$name]=1
    # resolved: a symlink (e.g. into a dev checkout) points outside the mounts
    mount_ro "$entry" "$home/.pi/agent/extensions/${entry##*/}"
  done
}

# Anthropic subscription or Bedrock, see "Claude login" in the usage. Fails if neither is set up.
claude_login_args() {
  case "${CLAUDE_CODE_USE_BEDROCK:-}" in
    1 | true | yes | on)
      echo "agent-container: claude uses Bedrock (CLAUDE_CODE_USE_BEDROCK)" >&2
      args+=(-e CLAUDE_CODE_USE_BEDROCK=1)
      return 0
      ;;
  esac

  # A token of its own, not the host's ~/.claude/.credentials.json: the refresh token in there works only once, so
  # host and container would log each other out (and on macOS the login is in the Keychain).
  local source=CLAUDE_CODE_OAUTH_TOKEN
  if [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && [ -e "$claude_token_file" ]; then
    source="$claude_token_file"
    CLAUDE_CODE_OAUTH_TOKEN="$(tr -d '[:space:]' <"$claude_token_file")" || die "cannot read $claude_token_file"
    [ -n "$CLAUDE_CODE_OAUTH_TOKEN" ] || die "$claude_token_file is empty (create a token with 'claude-setup-token')"
    export CLAUDE_CODE_OAUTH_TOKEN
  fi
  if [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
    echo "agent-container: claude uses the Anthropic subscription (token from $source)" >&2
    forward_env CLAUDE_CODE_OAUTH_TOKEN
    return 0
  fi

  if [ -n "${AWS_PROFILE:-}${AWS_ACCESS_KEY_ID:-}${AWS_BEARER_TOKEN_BEDROCK:-}" ]; then
    echo "agent-container: claude uses Bedrock (AWS credentials)" >&2
    args+=(-e CLAUDE_CODE_USE_BEDROCK=1)
    return 0
  fi

  echo "agent-container: no login for claude. Either run 'claude-setup-token' (Anthropic subscription)" \
    "or set AWS_PROFILE for Bedrock" >&2
  return 1
}

# User settings of the host claude, without its login and state (~/.claude/.credentials.json, ~/.claude.json).
claude_settings_args() {
  local image="$1" dir="$HOME/.claude" name entry
  local -A image_skills=()
  # an image without the list has no skills of its own
  while IFS= read -r name; do
    [ -z "$name" ] || image_skills[$name]=1
  done < <(image_names "$image" claude-skill-names)
  # not mounted in place: claude writes its settings (e.g. /config), so cmd_run copies the file in the container
  if [ -e "$dir/settings.json" ]; then
    mount_ro "$dir/settings.json" "$claude_settings_mount"
  fi
  # read-only: host claude executes from them. One mount per entry: symlinks (e.g. of home-manager) are resolved.
  for entry in "$dir"/{CLAUDE.md,keybindings.json,{agents,commands,hooks,output-styles,rules,skills}/*}; do
    if [ -L "$entry" ] && [ ! -e "$entry" ]; then
      echo "agent-container: ~/.claude/${entry#"$dir/"} not mounted: dangling symlink" >&2
      continue
    fi
    [ -e "$entry" ] || continue # missing, or a pattern without match
    # a mount would replace the image's skill. Silent for store links: the home-manager install of this repo.
    if [[ "$entry" == "$dir"/skills/* ]] && [ -n "${image_skills[${entry##*/}]+x}" ]; then
      [[ "$(readlink -f "$entry")" == /nix/store/* ]] ||
        echo "agent-container: ~/.claude/skills/${entry##*/} not mounted: the image has this skill" >&2
      continue
    fi
    mount_ro "$entry" "$home/.claude/${entry#"$dir/"}"
  done
}

claude_args() {
  # Session transcripts (keyed by the working directory, which is the same path on the
  # host) live on the host, so a later run can resume them (claude --resume).
  mkdir -p "$HOME/.claude/projects"
  args+=(-v "$HOME/.claude/projects:$home/.claude/projects")
  claude_settings_args "$1"
  forward_env ANTHROPIC_MODEL ANTHROPIC_SMALL_FAST_MODEL \
    ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL
}

# a shell in which every enabled agent works as with its own command
inspect_args() {
  if agent_enabled pi; then
    pi_args
  fi
  if agent_enabled claude; then
    claude_args "$1"
    claude_login_args || true # the shell and pi still work
  fi
}

# mount a host path at the same path in the container: PATH or PATH:ro
mount_args() {
  local path="$1" mode=""
  case "$path" in
    *:ro) path="${path%:ro}"; mode=":ro" ;;
  esac
  [ -n "$path" ] || die "--mount needs a path"
  # must exist, else docker creates it as a root-owned directory
  [ -e "$path" ] || die "--mount: $path does not exist"
  # absolute (not symlink-resolved) path, as on the host
  if [ -d "$path" ]; then
    path="$(cd "$path" && pwd)"
  else
    path="$(cd "$(dirname "$path")" && pwd)/$(basename "$path")"
  fi
  [ "$path" != "$PWD" ] || die "--mount: $path is the current directory, which is always mounted"
  args+=(-v "$path:$path$mode")
}

cmd_run() {
  local agent="$1"
  shift
  local image="agent-base:latest"
  local network=()
  local host_extensions=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --image) image="$2"; shift 2 ;;
      --network) network=(--network "$2"); shift 2 ;;
      --mount) mount_args "$2"; shift 2 ;;
      --no-host-extensions) host_extensions=0; shift ;;
      -h | --help) usage; exit 0 ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  if [ "$agent" != inspect ] && ! agent_enabled "$agent"; then
    die "$agent is not enabled: set my.agent-container.$agent.enable in the home-manager config," \
      "then run 'agent-container build'"
  fi
  require_docker
  check_image_agents "$image" "$agent"

  args+=(-v "$PWD:$PWD" -w "$PWD")
  args+=(--add-host host.docker.internal:host-gateway)
  # Rootless podman (as docker) maps the host user to root in the container, so the agent could not write to the
  # mounts. Map it to the same uid instead. The template fails with the real docker.
  if [ "$(docker info --format '{{.Host.Security.Rootless}}' 2>/dev/null || true)" = true ]; then
    args+=(--userns=keep-id)
  fi
  # A worktree refers to the git dir of its main checkout by absolute path.
  local git_dir
  git_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  case "$git_dir" in
    "" | "$PWD" | "$PWD"/*) ;;
    *) args+=(-v "$git_dir:$git_dir") ;;
  esac
  # The project MCP config may be a symlink out of the checkout (per-user file).
  if [ -L .pi/mcp.json ] && [ -e .pi/mcp.json ]; then
    local mcp
    mcp="$(readlink -f .pi/mcp.json)"
    case "$mcp" in
      "$PWD"/*) ;;
      *) args+=(-v "$mcp:$mcp:ro") ;;
    esac
  fi
  if [ -r "$ca_file" ]; then
    args+=(-v "$ca_file:/run/secrets/ca:ro")
  fi
  # Gradle home for every agent: a named volume (the image makes its mount point agent-owned). The dependencies
  # of the host are a read-only cache, so they are not downloaded again. The proxy config is generated in the
  # container (gradle-env.sh).
  args+=(-v "$gradle_volume:$home/.gradle")
  if [ -d "$HOME/.gradle/caches/modules-2" ]; then
    args+=(-v "$HOME/.gradle/caches/modules-2:/opt/gradle-ro-dep-cache/modules-2:ro" -e GRADLE_RO_DEP_CACHE=/opt/gradle-ro-dep-cache)
  fi
  "${agent}_args" "$image"
  if [ "$agent" = claude ]; then
    claude_login_args || exit 1
  fi
  if [ "$agent" != claude ] && agent_enabled pi; then
    extension_args "$image" "$host_extensions"
  fi
  proxy_args
  github_git_args

  # Resolve an AWS profile to plain env credentials; config files are not mounted.
  if [ -n "${AWS_PROFILE:-}" ] && [ -z "${AWS_ACCESS_KEY_ID:-}" ] && command -v aws >/dev/null; then
    local creds
    creds="$(aws configure export-credentials --profile "$AWS_PROFILE" --format env)"
    eval "$creds"
  fi
  forward_env AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN \
    AWS_REGION AWS_DEFAULT_REGION AWS_BEARER_TOKEN_BEDROCK

  local tty=()
  if [ -t 0 ] && [ -t 1 ]; then
    tty=(-it)
  fi

  local cmd="$agent"
  [ "$agent" != inspect ] || cmd=bash
  if [ "$agent" != pi ] && agent_enabled claude; then
    # Copy the user settings (see claude_settings_args) and skip the first-run dialogs (theme, security note,
    # trust of the mounted directory).
    # shellcheck disable=SC2016 # expanded in the container
    set -- sh -c 'settings="$1"; shift
      # the env block overrides the environment: drop what would change the login (see claude_login_args)
      [ ! -e "$settings" ] ||
        jq "del(.env.CLAUDE_CODE_USE_BEDROCK, .env.AWS_PROFILE)" "$settings" >"$HOME/.claude/settings.json"
      jq -n --arg dir "$PWD" "{theme: \"auto\", hasCompletedOnboarding: true,
      projects: {(\$dir): {hasTrustDialogAccepted: true}}}" >"$HOME/.claude.json"
      exec "$0" "$@"' "$cmd" "$claude_settings_mount" "$@"
    cmd=""
  fi
  exec docker run --rm "${tty[@]}" "${network[@]}" "${args[@]}" "$image" ${cmd:+"$cmd"} "$@"
}

case "${1:-}" in
  build) shift; cmd_build "$@" ;;
  prune-cache) shift; cmd_prune-cache "$@" ;;
  pi | claude | inspect) cmd_run "$@" ;;
  -h | --help) usage ;;
  "") usage >&2; exit 1 ;;
  *) die "unknown command '$1' (expected build, prune-cache, pi, claude or inspect; see --help)" ;;
esac
