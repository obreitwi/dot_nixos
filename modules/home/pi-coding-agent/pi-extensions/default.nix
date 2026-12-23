# The pi extensions of the agent-base container (my.pi-coding-agent.inContainer). Nix builds them from pinned sources:
# - npm packages (package.json, package-lock.json): nix fetches every tarball, dependencies included, with the
#   integrity hash of the lock. Install scripts run in the nix sandbox (no network).
# - themes (themes.json): fetchFromGitHub with a fixed commit and hash.
# Update the pins with `nix run .#update-pi-extensions` and review the diff.
pkgs: let
  inherit (pkgs) lib;

  # $out/node_modules: the hook of importNpmLock runs npm install and npm rebuild (the install scripts) offline
  npm = pkgs.importNpmLock.buildNodeModules {
    npmRoot = ./.;
    inherit (pkgs) nodejs;
    derivationArgs = {
      # same as .npmrc, which is not in the build directory
      npmFlags = ["--legacy-peer-deps"];
      nativeBuildInputs = [pkgs.autoPatchelfHook];
      # libstdc++ and libgcc for the prebuilt ast-grep binaries (pi-lens)
      buildInputs = [pkgs.stdenv.cc.cc.lib];
    };
  };

  themes = pkgs.fetchFromGitHub (lib.importJSON ./themes.json);

  npmPackage = name: "${npm}/node_modules/${name}";

  # npm packages that are pi packages
  npmExtensions = [
    "@zaganjade/pi-usage" # aggregated usage
    "pi-caveman" # caveman
    "pi-fzfp" # fuzzy picker for files
    "pi-lens" # lsp/linter integration
    "pi-vim" # vim mode
  ];

  update = pkgs.writeShellApplication {
    name = "update-pi-extensions";
    runtimeInputs = [pkgs.nodejs pkgs.git pkgs.jq pkgs.nix];
    text = builtins.readFile ./update.sh;
  };
in {
  inherit npm themes update;

  # package sources of settings.json (local paths: pi neither installs nor updates them)
  packages = ["${themes}"] ++ map npmPackage npmExtensions; # themes: for theme

  # the extension names, as a host or project extension directory would name them (the package directory name)
  extensionNames = map baseNameOf npmExtensions;
}
