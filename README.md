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

`docker/agent-base` builds a docker image with the coding agents `pi` and `claude`, their home-manager config
(`system/home-manager/agent-base.nix`) and development tools for both (`modules/home/agent-dev-packages.nix`). Nix runs
inside `docker build`, so no Linux builder is needed on the host. The `agent-container` wrapper
(`packages/agent-container`) comes with the module `modules/home/agent-container`:

* `my.agent-container.enable`: install the wrapper.
* `my.agent-container.pi.enable`, `my.agent-container.claude.enable`: the supported agents. The defaults are
  `my.pi-coding-agent.enable` and `my.claude.enable`. Set them to use an agent only in the container, or only on the host.

`agent-container build` puts only the supported agents into the image (flake outputs `agent-base-home`,
`agent-base-home-pi` and `agent-base-home-claude`), and the wrapper rejects the other commands. Rebuild the image after a
change. The image label `agent-base.agents` lists its agents.

* `agent-container build`: build `agent-base:latest` for the host arch, with the uid/gid
  of the calling user. A corporate CA (`$AGENT_CONTAINER_CA`, default
  `~/.local/share/certs/zscaler.cer`) is passed as a build secret.
  Built and fetched nix paths persist in a docker build cache mount. It is a
  signed local binary cache (see `docker/agent-base/build-root.sh`), so rebuilds
  do not fetch or compile again. Clear it via `agent-container prune-cache`.
  The pi extensions are pinned and built by nix, see [Pi extensions of the container](#pi-extensions-of-the-container).
  If the build times out or runs out of disk space, the docker VM is too small.
  Give it more resources, e.g. `colima stop && colima start --cpu 8 --memory 16 --disk 100`
  (colima can only grow the disk, not shrink it).
* `agent-container pi|claude|inspect [--image IMG] [--network NET] [--mount PATH[:ro]]... [--no-host-extensions] [--] [args...]`:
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
  The named Docker volume `agent-base-gradle` is the Gradle home of every agent; the host `~/.gradle` is not
  mounted (host Gradle runs its `init.d` scripts and reads its `gradle.properties`). The host
  `~/.gradle/caches/modules-2` is mounted read-only as `GRADLE_RO_DEP_CACHE`, so known dependencies are not
  downloaded again. The proxy goes to a generated `~/.gradle/gradle.properties` (`docker/agent-base/gradle-env.sh`),
  as Gradle ignores `HTTPS_PROXY`.
  * `pi` also mounts `~/.pi/agent/{sessions,auth.json,trust.json,skills,caveman.json,mcp.json,mcp-auth.json}`;
    `trust.json`, `mcp.json` and `skills` read-only (host pi executes from them). It also mounts the
    [host pi extensions](#host-pi-extensions) (`inspect` as well).
  * `claude` runs with an Anthropic subscription or via Bedrock, see [Claude login](#claude-login)
    (`ANTHROPIC_*MODEL` forwarded). It mounts `~/.claude/projects`, so `claude --resume` finds
    earlier sessions, and passes in the [user settings](#claude-user-settings). A minimal
    `~/.claude.json` (theme `auto`, onboarding done, current directory trusted) skips the
    first-run dialogs.
  * `inspect` is set up as for every supported agent.

The CA is added for nix, git, node and the JVM (a truststore with the CA via
`JAVA_TOOL_OPTIONS` and `JAVAX_NET_SSL_TRUSTSTORE`), see `docker/agent-base/ca-env.sh`. The image runs `bash`
by default; shells from `docker exec` load the CA via `~/.bashrc`/`~/.profile`.

Derived (project) images: `FROM agent-base:latest`, switch to `USER root` to build
dev dependencies with nix (`nix-command flakes` enabled), put them on `PATH`,
then switch back to `USER agent`. The entrypoint
(`/opt/agent-base/entrypoint`) loads the session variables and the CA.

With rootless podman as `docker`, the wrapper adds `--userns=keep-id`, so the agent can write to the mounted
directories. The first run after a build may take longer, as podman adapts the image to the uid mapping.

#### Claude login

`agent-container claude` prints which login it uses. The first match wins:

1. `CLAUDE_CODE_USE_BEDROCK=1` on the host: Bedrock.
2. `CLAUDE_CODE_OAUTH_TOKEN`, else the file `~/.config/agent-container/claude-oauth-token`: Anthropic subscription.
3. `AWS_PROFILE`, `AWS_ACCESS_KEY_ID` or `AWS_BEARER_TOKEN_BEDROCK`: Bedrock.

To use a subscription (Pro, Max, Team, Enterprise), run `claude-setup-token` once on the host. It comes with the claude
support of `agent-container` (`packages/claude-setup-token`) and needs `claude` on the host. It runs
`claude setup-token` (opens the browser), asks for the printed token and saves it in the file above, readable only by you.
It asks before replacing an existing token. The token is valid for one year; run it again to renew.

The container neither reads nor changes the login of the host `claude` (`~/.claude/.credentials.json`): its refresh
token works only once, so host and container would log each other out. The token does not support Remote Control and
claude.ai connectors. Unset `ANTHROPIC_*MODEL` if they hold Bedrock model IDs, which fail with a subscription.

**Security:** everything in the container can read the token, like the AWS and GitHub credentials.

#### Claude user settings

`agent-container claude` (and `inspect`) takes these from the host `~/.claude`:

* `settings.json`: copied at start. Changes in the container (e.g. via `/config`) are lost on exit.
  `CLAUDE_CODE_USE_BEDROCK` and `AWS_PROFILE` of its `env` block are dropped, as they would override the
  [login](#claude-login).
* `CLAUDE.md`, `keybindings.json` and the entries of `agents`, `commands`, `hooks`, `output-styles`, `rules` and
  `skills`: mounted read-only, symlinks resolved.

If claude is enabled, this repo's skills (`modules/home/agent-skills`) and the [memelint plugin](#memelint) are installed
into `~/.claude/skills`, on the host and in the image. In the container, the image's skills win over host and project skills
of the same name.

Not passed in: plugins, and `~/.claude.json` (user-scope MCP servers, login state). Commands in `settings.json` (hooks,
status line) only work if their programs and paths exist in the container. Its `env` values, including secrets, are
readable in the container.

#### memelint

`modules/home/memelint` installs `memelint`, a linter for Simplified Technical English, if an agent is enabled. For
claude it also installs a plugin (`~/.claude/skills/memelint`, `my.memelint.claude.enable`). After each edit of a project
file, its hook sends claude the findings in the new text. It does not report findings in old text. To clean up a file,
ask for it. pi gets the findings through pi-lens (`modules/home/pi-coding-agent/pi-lens/README.md`).

#### Host pi extensions

Each entry of `~/.pi/agent/extensions` (a directory, or a `.ts`/`.js` file) is mounted read-only, one mount per entry,
at `/home/agent/.pi/agent/extensions/`. Symlinks are resolved. Other files are skipped.

If two extensions register the same flag or tool, pi does not load the second one. It reports an error, e.g.
`Flag "--auto-exit" conflicts with …`. Therefore extensions are compared by name (the directory name, or the file
name without `.ts`/`.js`), and the first one wins:

1. the image: the pinned packages (e.g. `pi-lens`) and the extensions of this repo (`auto-exit`). The list is in the
   image (`~/.nix-profile/share/pi-extension-names`).
2. the project: `.pi/extensions` of the current directory. A directory with the name of an image extension is hidden
   by an empty tmpfs mount (one line on stderr names them). A file cannot be hidden (warning).
3. the host: an entry with a name that is already taken is not mounted (warning).

**Security:** the host extensions are not pinned (unlike the image's). They run in the container next to the AWS and
GitHub credentials. Use `--no-host-extensions` if you do not trust them. Extensions with native macOS binaries may
fail to load in Linux; pi then logs a load error and starts.

#### Pi extensions of the container

The pi extensions run inside the agent process, which holds the credentials of the container. In the container
(`my.pi-coding-agent.inContainer`) every extension is therefore pinned and has an integrity hash
(`modules/home/pi-coding-agent/pi-extensions`):

* npm packages: `package.json` (exact versions) and `package-lock.json` (integrity hash of every tarball,
  dependencies included). Nix builds them, and their install scripts run in the nix sandbox.
* Themes: `themes.json` (commit and hash).

`pi-subagents` is left out for now. On the host, pi installs and updates its packages itself.

To update, run `nix run .#update-pi-extensions` (all packages and the themes). For one package only, run
`nix run .#update-pi-extensions -- pi-lens@4.7.0`; the themes stay. Review the diff of the lock file and the
upstream changes like a dependency update, commit, and rebuild the image with `agent-container build`.
