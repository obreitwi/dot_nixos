{
  lib,
  config,
  pkgs,
  ...
}: {
  options.my.packages.extended = lib.mkOption {
    default = true;
    type = lib.types.bool;
  };

  config = lib.mkIf config.my.packages.extended {
    home.packages = with pkgs;
      [
        # own stuff
        asfa
        pydemx

        ptpython # calculator replacement

        # dev
        # diffoscope # build error
        grpcurl

        dateutils
        moreutils

        sqlite-interactive

        # curl on darwin does not use system CAs
        curl
        # disabled since not in use right now
        # k9s
        # kubecolor
        # kubectl

        #sem-diff # build issues

        circumflex # browser hackernews from terminal

        # formatter
        # nixpkgs-fmt # not used
        nixfmt
        alejandra

        # nix tooling
        hydra-check
        update-nix-fetchgit

        # pen-and-paper tools
        haskellPackages.dice

        # encode qr codes
        qrencode

        # reversing patches
        patchutils

        # videos
        mpv
        vlc
        yt-dlp

        # json tooling
        fixjson

        libreoffice
        pkgs.stable.censor # build problems with mupdf

        # tools
        archivemount # mount archives as loopback
        ast-grep
        btop
        cloc
        duf
        entr
        ets # timestamps for commands
        fastgron
        fd
        findutils
        gh
        gifski # create hihg-quality GIFs
        gnumake
        gum # for shell scripts
        htop-vim
        hyperfine
        miller
        mtr
        numbat # scientific calculator
        pandoc
        pkgs.stable.certbot-full
        progress # show progress of coretuils program (via external inspection)
        pv # progress visualizer
        silicon # make nice code screenshots
        spacer # spacer for command output
        speedtest-cli
        sttr # string conversions
        trippy # rust bases replacement for mtr
        viddy
        zoxide

        # Temp
        hermit
      ]
      ++ (
        if pkgs.stdenv.system == "x86_64-linux"
        then [
          # fzf based systemctl tui
          isd # trying out against sysz
          sysz # trying out against isd
          util-linux
        ]
        else []
      );
  };
}
