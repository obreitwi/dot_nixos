{
  pkgs,
  lib,
}: let
  version = "v0.30.1";
in
  pkgs.rustPlatform.buildRustPackage {
    pname = "sem";
    inherit version;

    src = pkgs.fetchFromGitHub {
      owner = "ataraxy-labs";
      repo = "sem";
      rev = version;
      sha256 = "sha256-YmauBVqS0n3tEfpymicjjmBBiR3TRm1V90wxa6m8d8o";
    };

    cargoHash = "sha256-Fn/GURsUWEABjA4TbxE6qe2qo5zn0+GdksJg+RLz8C0=";

    doCheck = false; # There are known broken tests, use as is.

    nativeBuildInputs = [
      pkgs.pkg-config
    ];

    buildAndTestSubdir = "crates/sem-cli";

    cargoRoot = "crates";

    buildInputs = [
      pkgs.libgit2
      pkgs.openssl
      pkgs.sqlite
      pkgs.zstd
    ];

    meta = {
      description = "A semantic versioning tool for local development";
      homepage = "https://github.com/ataraxy-labs/sem";
      license = lib.licenses.mit;
      maintainers = [lib.maintainers.obreitwi];
      mainProgram = "sem";
    };
  }
