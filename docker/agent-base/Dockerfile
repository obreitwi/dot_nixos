# agent-base: coding agents (pi, claude) with their home-manager config from this flake.
# Build via `agent-container build` (context: root of this repository).
FROM docker.io/nixos/nix:2.35.4

ARG AGENT_UID=501
ARG AGENT_GID=20
# the agents in the image, see build-root.sh
ARG AGENTS="pi claude"

COPY docker/agent-base/entrypoint docker/agent-base/ca-env.sh docker/agent-base/gradle-env.sh /opt/agent-base/

# max-jobs: build independent derivations in parallel (default: one at a time)
RUN printf '%s\n' "experimental-features = nix-command flakes" "max-jobs = auto" >>/etc/nix/nix.conf

# The cache mounts persist between builds (inside colima), see build-root.sh.
RUN --mount=type=bind,target=/src \
    --mount=type=secret,id=ca \
    --mount=type=cache,id=agent-base-nix,target=/nix-cache \
    --mount=type=cache,id=agent-base-nix-fetcher,target=/root/.cache/nix \
    AGENT_UID="$AGENT_UID" AGENT_GID="$AGENT_GID" AGENTS="$AGENTS" \
    /opt/agent-base/entrypoint sh /src/docker/agent-base/build-root.sh

# read by agent-container
LABEL agent-base.agents="$AGENTS"

ENV USER=agent \
    PATH=/home/agent/.nix-profile/bin:/nix/var/nix/profiles/default/bin
USER agent
WORKDIR /home/agent

# the pi extensions are pinned and built by nix (modules/home/pi-coding-agent/pi-extensions)
ENTRYPOINT ["/opt/agent-base/entrypoint"]
CMD ["bash"]
