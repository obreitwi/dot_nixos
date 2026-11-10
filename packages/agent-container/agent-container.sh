# Build the agent-base docker image (see docker/agent-base in dot_nixos) and
# run a coding agent (pi or claude) in it.

set -Eeuo pipefail
shopt -s inherit_errexit

flake_dir="${NH_FLAKE:-$HOME/git/dot_nixos}"
ca_file="${AGENT_CONTAINER_CA:-$HOME/.local/share/certs/zscaler.cer}"
pi_dir="$HOME/.pi/agent"
home=/home/agent

usage() {
  cat <<EOF
Usage:
  agent-container build [--update-extensions] [--uid N] [--gid N] [docker-build-args...]
  agent-container pi|claude|inspect [--image IMG] [--network NET]
                            [--mount PATH[:ro]]... [--] [args...]
  agent-container prune-cache [docker-buildx-prune-args...]
  agent-container -h|--help

Commands:
  build               Build agent-base:latest from \$NH_FLAKE (now: $flake_dir).
                      If it times out or runs out of disk space, give the
                      docker VM more resources, e.g. colima stop &&
                      colima start --cpu 8 --memory 16 --disk 100.
  pi                  Run pi in the current directory (mounted at the same path),
                      with ~/.pi/agent state mounted.
  claude              Run claude (via Bedrock) in the current directory; only
                      AWS credentials, the CA, GitHub token and git author
                      are passed in, and ~/.claude/projects (sessions) mounted.
  (all agents)        ~/.gradle is mounted.
  inspect             Run bash in the current directory, set up as for pi and
                      claude (e.g. to check the environment).
  prune-cache         Remove the nix build cache of the image (cache mounts;
                      the next build starts from zero). E.g. -f: no prompt.

Build options:
  --update-extensions Update the pi extensions to their latest version (else
                      the ones of the current image are kept)
  --uid N             uid of the agent user (default: $(id -u))
  --gid N             gid of the agent user (default: $(id -g))

Run options:
  --image IMG         Image to run (default: agent-base:latest)
  --network NET       Docker network to attach to
  --mount PATH[:ro]   Also mount PATH at the same path (read-only with :ro);
                      repeatable. The current directory is always mounted,
                      and the git common dir of a worktree as well.
  --                  Pass all remaining arguments to the agent (or bash)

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
  local uid gid update_extensions=""
  uid="$(id -u)"
  gid="$(id -g)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --update-extensions) update_extensions=1; shift ;;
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

  # The pi extensions layer of the Dockerfile is cached per PI_EXTENSIONS_BUILD_ID: a new value fetches
  # the latest extensions, the value of the current image (its label) keeps them.
  local extensions_id=""
  if [ -n "$update_extensions" ]; then
    extensions_id="$(date +%s)-$$"
  else
    extensions_id="$(docker image inspect -f '{{ index .Config.Labels "pi-extensions-build-id" }}' \
      agent-base:latest 2>/dev/null || true)"
    # no image or no label
    [ "$extensions_id" != "<no value>" ] || extensions_id=""
  fi

  exec docker build \
    --build-arg "AGENT_UID=$uid" \
    --build-arg "AGENT_GID=$gid" \
    --build-arg "PI_EXTENSIONS_BUILD_ID=$extensions_id" \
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
  mkdir -p "$pi_dir/sessions" "$pi_dir/skills" "$pi_dir/pi-subagents"
  local f
  for f in auth.json trust.json; do
    if [ ! -e "$pi_dir/$f" ]; then
      (umask 077 && echo '{}' >"$pi_dir/$f")
    fi
  done
  args+=(
    -v "$pi_dir/sessions:$home/.pi/agent/sessions"
    -v "$pi_dir/auth.json:$home/.pi/agent/auth.json"
    -v "$pi_dir/trust.json:$home/.pi/agent/trust.json"
    -v "$pi_dir/skills:$home/.pi/agent/skills:ro"
    -v "$pi_dir/pi-subagents:$home/.pi/agent/pi-subagents"
  )
  # optional files; mcp.json holds the global MCP servers
  for f in caveman.json mcp.json mcp-auth.json; do
    if [ -e "$pi_dir/$f" ]; then
      args+=(-v "$pi_dir/$f:$home/.pi/agent/$f")
    fi
  done
}

claude_args() {
  # Session transcripts (keyed by the working directory, which is the same path on the
  # host) live on the host, so a later run can resume them (claude --resume).
  mkdir -p "$HOME/.claude/projects"
  args+=(-v "$HOME/.claude/projects:$home/.claude/projects" -e CLAUDE_CODE_USE_BEDROCK=1)
  forward_env ANTHROPIC_MODEL ANTHROPIC_SMALL_FAST_MODEL \
    ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL
}

# a shell in which pi and claude both work as with their own command
inspect_args() {
  pi_args
  claude_args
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
  while [ $# -gt 0 ]; do
    case "$1" in
      --image) image="$2"; shift 2 ;;
      --network) network=(--network "$2"); shift 2 ;;
      --mount) mount_args "$2"; shift 2 ;;
      -h | --help) usage; exit 0 ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  require_docker

  args+=(-v "$PWD:$PWD" -w "$PWD")
  args+=(--add-host host.docker.internal:host-gateway)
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
  # Gradle home for every agent; the image's own ~/.gradle is not writable by the agent user.
  # Create the mount source, else docker creates it as a root-owned directory.
  mkdir -p "$HOME/.gradle"
  args+=(-v "$HOME/.gradle:$home/.gradle")
  "${agent}_args"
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
  if [ "$agent" = claude ]; then
    # Skip the first-run dialogs (theme, security note, trust of the mounted directory).
    # shellcheck disable=SC2016 # expanded in the container
    set -- sh -c 'jq -n --arg dir "$PWD" "{theme: \"auto\", hasCompletedOnboarding: true,
      projects: {(\$dir): {hasTrustDialogAccepted: true}}}" >"$HOME/.claude.json"
      exec claude "$@"' claude "$@"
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
