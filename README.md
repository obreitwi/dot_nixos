<div align="center">
  
# .nixos - central configuration for all my machines 

</div>

`nixpkgs` is used in several ways:
* As nixOS installation on desktops and my root.
* Via home-manager on top of Ubuntu.
* as standalone-`nixvim` configuration to be used everywhere else

### Install

#### NixOS
* Install NixOS via install medium.
* Activate flake. 

#### Non-NixOS
* Install nix
  Note to add yourself to `nix-users` on arch…

* Enable experimental features: nix-command flakes
  Add to `/etc/nix/nix.conf`:
```
experimental-features = nix-command flakes
```

* Run `./utils/install-non-nixos.sh`

### agent-base docker image

`docker/agent-base` builds a docker image with `pi` and its home-manager config
(`modules/home/pi-coding-agent`, Bedrock settings, skills, pi packages pre-installed)
plus `claude`. Nix runs inside `docker build`, so no Linux builder is needed on
the host. The `agent-container` wrapper (`packages/agent-container`) comes with
the pi module (host only).

* `agent-container build`: build `agent-base:latest` for the host arch, with the uid/gid
  of the calling user. A corporate CA (`$AGENT_CONTAINER_CA`, default
  `~/.local/share/certs/zscaler.cer`) is passed as a build secret.
  Built and fetched nix paths persist in a docker build cache mount. It is a
  signed local binary cache (see `docker/agent-base/build-root.sh`), so rebuilds
  do not fetch or compile again. Clear it via `agent-container prune-cache`.
  The pi extensions layer is kept from the current image (label `pi-extensions-build-id`);
  `agent-container build --update-extensions` fetches their latest versions.
  If the build times out or runs out of disk space, the docker VM is too small.
  Give it more resources, e.g. `colima stop && colima start --cpu 8 --memory 16 --disk 100`
  (colima can only grow the disk, not shrink it).
* `agent-container pi|claude|inspect [--image IMG] [--network NET] [--mount PATH[:ro]]... [--] [args...]`:
  run the agent (`inspect`: bash) in the current directory. The directory is mounted at the same
  path as on the host, the CA read-only. The git common dir of a worktree and the
  target of a symlinked `.pi/mcp.json` are mounted at the same path as well. Each `--mount` adds another path at the
  same path (read-only with `:ro`). AWS credentials are forwarded as env
  variables (an `AWS_PROFILE` is resolved via `aws configure export-credentials`).
  The GitHub token (`GH_TOKEN`/`GH_ENTERPRISE_TOKEN`, else `gh auth token`),
  `GH_HOST` and the git author (`GIT_AUTHOR_*`/`GIT_COMMITTER_*`, else
  `git config user.{name,email}`) are forwarded as well.
  Git over https authenticates via `gh auth git-credential`. An HTTP(S) proxy of the host
  (`$AGENT_CONTAINER_PROXY`, `host:port`, default `127.0.0.1:8888` if it
  listens, empty: none) is passed in, a loopback host via `host.docker.internal`.
  `~/.gradle` is mounted for every agent.
  * `pi` also mounts `~/.pi/agent/{sessions,auth.json,trust.json,skills,pi-subagents,caveman.json,mcp.json,mcp-auth.json}`.
  * `claude` runs via Bedrock (`CLAUDE_CODE_USE_BEDROCK=1`, `ANTHROPIC_*MODEL`
    forwarded). It mounts only `~/.claude/projects`, so `claude --resume` finds
    earlier sessions. A minimal `~/.claude.json` (theme `auto`, onboarding done,
    current directory trusted) skips the first-run dialogs.
  * `inspect` is set up as for both `pi` and `claude`.

The CA is added for nix, git, node and the JVM (a truststore with the CA via
`JAVA_TOOL_OPTIONS` and `JAVAX_NET_SSL_TRUSTSTORE`), see `docker/agent-base/ca-env.sh`. The image runs `bash`
by default; shells from `docker exec` load the CA via `~/.bashrc`/`~/.profile`.

Derived (project) images: `FROM agent-base:latest`, switch to `USER root` to build
dev dependencies with nix (`nix-command flakes` enabled), put them on `PATH`,
then switch back to `USER agent`. The entrypoint
(`/opt/agent-base/entrypoint`) loads the session variables and the CA.
