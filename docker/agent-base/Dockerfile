# agent-base: pi coding agent with its home-manager config from this flake.
# Build via `agent-container build` (context: root of this repository).
FROM nixos/nix:2.35.4

ARG AGENT_UID=501
ARG AGENT_GID=20

COPY docker/agent-base/entrypoint docker/agent-base/ca-env.sh /opt/agent-base/

# max-jobs: build independent derivations in parallel (default: one at a time)
RUN printf '%s\n' "experimental-features = nix-command flakes" "max-jobs = auto" >>/etc/nix/nix.conf

# The cache mounts persist between builds (inside colima), see build-root.sh.
RUN --mount=type=bind,target=/src \
    --mount=type=secret,id=ca \
    --mount=type=cache,id=agent-base-nix,target=/nix-cache \
    --mount=type=cache,id=agent-base-nix-fetcher,target=/root/.cache/nix \
    AGENT_UID="$AGENT_UID" AGENT_GID="$AGENT_GID" \
    /opt/agent-base/entrypoint sh /src/docker/agent-base/build-root.sh

ENV USER=agent \
    PATH=/home/agent/.nix-profile/bin:/nix/var/nix/profiles/default/bin
USER agent
WORKDIR /home/agent

# pre-install the pi packages from settings.json so pi starts without network.
# docker reuses this layer while PI_EXTENSIONS_BUILD_ID stays the same. agent-container build passes
# the value of the label of the current image, `build --update-extensions` a new one (latest extensions).
ARG PI_EXTENSIONS_BUILD_ID
RUN --mount=type=secret,id=ca,uid=$AGENT_UID \
    echo "pi extensions build: ${PI_EXTENSIONS_BUILD_ID:-unset}" && \
    /opt/agent-base/entrypoint pi update --extensions
LABEL pi-extensions-build-id=$PI_EXTENSIONS_BUILD_ID

ENTRYPOINT ["/opt/agent-base/entrypoint"]
CMD ["bash"]
