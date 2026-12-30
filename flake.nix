{
  description = "Full NixOS configuration (still in evaulation phase)";

  outputs = {...}: let
    tack = import ./.tack;

    linux = "x86_64-linux";
    darwin = "aarch64-darwin";

    perSystem = system: let
      overlays = [
        tack.backlight.overlays.default

        (final: prev: {
          stable = import tack.nixpkgs-stable args-import-nixpkgs;

          #flameshot = prev.flameshot.overrideAttrs (flameshot_final: flameshot_prev: {
          #src = prev.fetchFromGitHub {
          #owner = "flameshot-org";
          #repo = "flameshot";
          #rev = "53d4da8fcd0e00b755b3329674b756d9777d3a89";
          #hash = "sha256-uBhu8y78/+80mnkKZjf9ArjycTGx4lPa9LZ2cc7VWFo=";
          #};
          #});

          agent-container = prev.callPackage (import ./packages/agent-container) {};
          asfa-dev = tack.asfa.packages.${prev.stdenv.hostPlatform.system}.default;
          claude-setup-token = prev.callPackage (import ./packages/claude-setup-token) {};
          blobdrop = tack.blobdrop.packages.${prev.stdenv.hostPlatform.system}.default;
          grpcrl = prev.callPackage (import ./packages/grpcrl) {};
          neorg-task-sync = tack.neorg-task-sync.packages.${prev.stdenv.hostPlatform.system}.default;
          pydemx = prev.callPackage (import "${tack.pydemx}") {}; # hacky way to include flake
          revcli = tack.revcli.packages.${prev.stdenv.hostPlatform.system}.default.overrideAttrs (final: prev: {
            __intentionallyOverridingVersion = true;
            version = tack.revcli.shortRev;
          });
          toggle-bluetooth-audio = prev.callPackage (import ./packages/toggle-bluetooth-audio.nix) {};
          toggle-external-monitor = prev.callPackage (import ./packages/toggle-external-monitor) {};
          ptpython = prev.callPackage (import ./packages/ptpython.nix) {};
          hyprnavi = prev.callPackage (import ./packages/hyprnavi.nix) {};

          memelint = tack.memelint.packages.${prev.stdenv.hostPlatform.system}.default;

          sem-diff = prev.callPackage (import ./packages/sem) {};

          kotlin-lsp = prev.callPackage (import ./packages/nixpkgs/kotlin-lsp.nix) {
            #unar = pkgs.stable.unar;
            /*
            unar from unstable has build issue
            */
          };

          mergiraf = prev.mergiraf.overrideAttrs {
            # Checks currently pull in an otherwise unused jujutsu which fails to build on MacOS
            doCheck = false;
          };

          #lsd = prev.lsd.overrideAttrs (
          #lsd-final: lsd-prev: let
          #src = prev.fetchFromGitHub {
          #owner = "jeffmylife";
          #repo = "lsd";
          #rev = "55c7f67a3c0197cc23bc74580ad6df627f8bffa7";
          #hash = "sha256-8C3K++lremIbIBDWNfgW9vPX/5HLBg58yWDsGLf5eSk=";
          #};
          #in {
          #inherit src;
          #version = "1.2.0-loc-dev";

          #cargoDeps = final.rustPlatform.fetchCargoVendor {
          #inherit src;
          #hash = "sha256-NeXUc+KRVl6g9VJd8jmUOxy44XwxAOMdn7B93hmAwQw=";
          #};
          #}
          #);

          # pinned due to build failures
          # https://hydra.nixos.org/build/323311772
          #ast-grep = prev.callPackage (import ./packages/nixpkgs/ast-grep_0_40_5.nix) {};

          # experimental drop-in replacement of oil.nvim with canola
          #lua51packages.oil-nvim = prev.callPackage (
          #{
          #buildLuarocksPackage,
          #fetchurl,
          #fetchzip,
          #luaOlder,
          #nvim-web-devicons,
          #}:
          #buildLuarocksPackage {
          #pname = "oil.nvim";
          #version = "2.15.0-1";
          #knownRockspec =
          #(fetchurl {
          #url = "mirror://luarocks/canola.nvim-0.1.0-1.rockspec";
          #sha256 = "";
          #}).outPath;
          #src = fetchzip {
          #url = "https://github.com/barrettruth/canola.nvim/archive/refs/tags/v0.1.0.zip";
          #sha256 = "";
          #};

          #disabled = luaOlder "5.1";
          #propagatedBuildInputs = [nvim-web-devicons];

          #meta = {
          #homepage = "https://github.com/barrettruth/canola.nvim";
          #license.fullName = "MIT";
          #description = "Neovim file explorer: edit your filesystem like a buffer";
          #};
          #}
          #) {};
        })
      ];

      args-import-nixpkgs = {
        inherit system overlays;
        config = {
          allowUnfree = true;

          permittedInsecurePackages = [
            "libsoup-2.74.3" # needed for ctirx_workspace
          ];
        };
      };
      pkgs = import tack.nixpkgs args-import-nixpkgs;

      # specialArgs computes inputs for nixos/hm modules
      baseSpecialArgs = {
        nixpkgs = tack.nixpkgs;
        inherit (tack) dot-desktop dot-zsh home-manager nixGL;
        nixvimOptions = tack.nixvim.packages.${system}.options-json + /share/doc/nixos/options.json;
      };
      specialArgs = {hostname}:
        baseSpecialArgs
        // {
          myUtils = import ./utils/lib.nix;
          inherit hostname;
        };

      # nixvimLib = nixvim.lib.${system};
      nixvim' = tack.nixvim.legacyPackages.${system};
      nixvimModule = {
        pkgs,
        specialArgs ? baseSpecialArgs,
        module ? (import ./system/nixvim),
      }: {
        inherit pkgs module; # or alternatively, set `system`
        # You can use `extraSpecialArgs` to pass additional arguments to your module files
        extraSpecialArgs = {hostname = null;} // specialArgs // (import ./modules/nixvim/utils.nix);
      };

      hm-nixvim = {
        module ? null,
      }: {
        pkgs,
        hostname,
        ...
      }: let
        module' =
          if module == null
          then (import ./modules/nixvim)
          else module;
      in {
        home.packages = let
          nvim =
            nixvim'.makeNixvimWithModule
            (nixvimModule {
              inherit pkgs;
              module = module';
              specialArgs = specialArgs {inherit hostname;};
            });
        in [
          nvim
        ];
      };

      nixOS = {
        type,
        hostname,
        username ? "obreitwi",
      }: let
        hm-user = {username}: {...}: {
          imports = [
            ./modules/home
            ./system/home-manager/common.nix
            (hm-nixvim {})
            {my.username = username;}
          ];

          my.isNixOS = true;
        };
      in
        tack.nixpkgs.lib.nixosSystem {
          inherit pkgs;

          modules =
            [
              tack.stylix.nixosModules.stylix
              {
                _module.args = specialArgs {inherit hostname;}; # make sure that regular home-modules can access special args as well
                nixpkgs = {inherit overlays;};
                networking.hostName = hostname;
              }
              ./system/nixos/configuration-${type}.nix
              ./system/nixos/hardware-configuration/${hostname}.nix
              ./system/nixos/customization/${hostname}.nix

              tack.lanzaboote.nixosModules.lanzaboote

              tack.nix-index-database.nixosModules.nix-index

              # make home-manager as a module of nixos
              # so that home-manager configuration will be deployed automatically when executing `nixos-rebuild switch`
              tack.home-manager.nixosModules.home-manager
              {
                home-manager.useGlobalPkgs = true; # NOTE: Needs to be set for custom pkgs built in flake to be used!
                home-manager.useUserPackages = true; # NOTE: Needs to be set for custom pkgs built in flake to be used!

                home-manager.users =
                  {
                    ${username} = hm-user {inherit username;};
                  }
                  // (
                    if (builtins.elem hostname ["gentian"])
                    then {
                      root = hm-user {username = "root";};
                    }
                    else {}
                  );

                # Optionally, use home-manager.extraSpecialArgs to pass arguments to home.nix
                home-manager.extraSpecialArgs = specialArgs {inherit hostname;};
              }
            ]
            ++ (tack.nixpkgs.lib.optionals (type == "server") [tack.mailserver.nixosModules.default]);
        };

      hm = {
        hostname,
        username,
        modules ? [],
        hm-module-nixvim ? null,
      }:
        tack.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules =
            [
              tack.stylix.homeModules.stylix
              {_module.args = specialArgs {inherit hostname;};}
              {my.username = username;}
              (hm-nixvim {module = hm-module-nixvim;})
            ]
            ++ modules ++ hm-modules-default;
        };

      # home-manager config baked into the agent-base docker image (see docker/agent-base), for the given agents
      agent-base-home = agents:
        (tack.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            ./system/home-manager/agent-base.nix
            {
              my.pi-coding-agent.enable = builtins.elem "pi" agents;
              my.claude.enable = builtins.elem "claude" agents;
            }
          ];
        })
        .activationPackage;

      # one output for each set of agents, see docker/agent-base/build-root.sh
      agent-base-homes = {
        agent-base-home = agent-base-home ["pi" "claude"];
        agent-base-home-pi = agent-base-home ["pi"];
        agent-base-home-claude = agent-base-home ["claude"];
      };

      hm-modules-default = [
        ./system/home-manager/non-nixos.nix
        tack.nix-index-database.homeModules.nix-index
        (
          {
            lib,
            config,
            ...
          }:
            lib.mkIf (!config.my.isNixOS) {
              nix.registry = {
                nixpkgs.flake = tack.nixpkgs;
                nixpkgs-stable.flake = tack.nixpkgs-stable;
              };
            }
        )
      ];
    in {
      inherit
        hm
        nixOS
        nixvim'
        nixvimModule
        agent-base-homes
        pkgs
        ;

      nvim = hostname:
        nixvim'.makeNixvimWithModule (nixvimModule {
          inherit pkgs;
          specialArgs = {inherit hostname;};
        });
    };
  in {
    checks = {
      # NOTE: Does not work as of yet: error: 'nvim' is not a valid system type, at /nix/store/…-source/flake.nix:254:7
      # nvim = nixvimLib.check.mkTestDerivationFromNixvimModule ({name = "test nvim config";} // nixvimModule);
    };

    nixosConfigurations.gentian = (perSystem linux).nixOS {
      hostname = "gentian";
      type = "server";
    };

    nixosConfigurations.mucku = (perSystem linux).nixOS {
      hostname = "mucku";
      type = "desktop";
    };
    nixosConfigurations.nimir = (perSystem linux).nixOS {
      hostname = "nimir";
      type = "desktop";
    };
    nixosConfigurations.dimir = (perSystem linux).nixOS {
      hostname = "dimir";
      type = "desktop";
    };

    homeConfigurations."oliver.breitwieser@al-mac-150769" = (perSystem darwin).hm {
      hostname = "al-mac-150769";
      username = "oliver.breitwieser";
      modules = [
        ./system/home-manager/mac-restricted.nix
      ];
      hm-module-nixvim = import ./system/nixvim/mac-restricted.nix;
    };

    homeConfigurations."oliver.breitwieser@mimir" = (perSystem linux).hm {
      hostname = "mimir";
      username = "oliver.breitwieser";
      modules = [
        ./modules/home # default config for everything
        ./modules/home/xsession # xsession for xmonad setup
      ];
    };

    homeConfigurations."oliver.breitwieser@minir" = (perSystem linux).hm {
      hostname = "minir";
      username = "oliver.breitwieser";
      modules = [
        ./modules/home # default config for everything
        ./modules/home/xsession # xsession for xmonad setup
      ];
    };

    packages.${darwin} = {
      nvim = (perSystem darwin).nvim "generic-darwin";
      update-pi-extensions = (import ./modules/home/pi-coding-agent/pi-extensions (perSystem darwin).pkgs).update;
    };
    packages.${linux} =
      {
        nvim = (perSystem linux).nvim "generic-linux";
        update-pi-extensions = (import ./modules/home/pi-coding-agent/pi-extensions (perSystem linux).pkgs).update;
      }
      // (perSystem linux).agent-base-homes;
    packages.aarch64-linux =
      {
        update-pi-extensions = (import ./modules/home/pi-coding-agent/pi-extensions (perSystem "aarch64-linux").pkgs).update;
      }
      // (perSystem "aarch64-linux").agent-base-homes;

    formatter.${linux} = (perSystem linux).pkgs.alejandra;
    formatter.${darwin} = (perSystem linux).pkgs.alejandra;
    #formatter.${system} = pkgs.nixfmt-rfc-style;
  };
}
