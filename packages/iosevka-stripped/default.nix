{
  stdenvNoCC,
  findutils,
  writers,
  python3,
  nerd-fonts,
  noto-fonts-color-emoji,
}: let
  stripEmojis =
    writers.writePython3Bin "strip-emojis" {
      libraries = [python3.pkgs.fonttools];
    } /* python */ ''
      import os
      import sys
      from fontTools.ttLib import TTFont

      emoji_font_path, src_path, out_dir = sys.argv[1:4]

      # Collect codepoints handled by the color emoji font, excluding
      # ASCII/Latin/punctuation (< 0x2000) so Iosevka keeps digits, #, *, etc.
      emoji_cps = {
          cp for cp in TTFont(emoji_font_path).getBestCmap()
          if cp >= 0x2000
      }

      font = TTFont(src_path)
      for table in font["cmap"].tables:
          for cp in list(table.cmap.keys()):
              if cp in emoji_cps:
                  del table.cmap[cp]

      out_path = os.path.join(out_dir, os.path.basename(src_path))
      font.save(out_path)
    '';

  stripFont = {
    pname,
    fontPkg,
  }:
    stdenvNoCC.mkDerivation {
      inherit pname;
      version = fontPkg.version;

      dontUnpack = true;
      nativeBuildInputs = [
        findutils
        stripEmojis
      ];

      buildPhase = ''
        runHook preBuild

        mkdir -p stripped
        emoji_font=$(find "${noto-fonts-color-emoji}/share/fonts" -type f -name "*.ttf" | head -n 1)

        find "${fontPkg}/share/fonts" -type f \( -name "*.ttf" -o -name "*.otf" \) -print0 \
          | xargs -0 -P "$(nproc)" -I {} \
            strip-emojis "$emoji_font" "{}" stripped

        if [ -z "$(ls -A stripped)" ]; then
          echo "ERROR: No font files found in ${fontPkg}/share/fonts" >&2
          exit 1
        fi

        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall

        mkdir -p "$out/share/fonts/truetype" "$out/share/fonts/opentype"
        find stripped -maxdepth 1 -type f -name "*.ttf" -exec cp -v -t "$out/share/fonts/truetype/" {} +
        find stripped -maxdepth 1 -type f -name "*.otf" -exec cp -v -t "$out/share/fonts/opentype/" {} +

        rmdir --ignore-fail-on-non-empty "$out/share/fonts/truetype" "$out/share/fonts/opentype"

        runHook postInstall
      '';
    };
in {
  iosevka = stripFont {
    pname = "iosevka-nerd-no-emoji";
    fontPkg = nerd-fonts.iosevka;
  };

  iosevka-term = stripFont {
    pname = "iosevka-term-nerd-no-emoji";
    fontPkg = nerd-fonts.iosevka-term;
  };
}
