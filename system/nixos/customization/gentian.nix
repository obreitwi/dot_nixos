{
  pkgs,
  myUtils,
  lib,
  ...
}: let
  inherit (lib.strings) optionalString;

  traceRequestsWithLua = false;

  commonProxyConfig = ''
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Server $hostname;
  '';

  nginxDefault = domain:
    {
      extraConfig =
        ''
          disable_symlinks off;
        ''
        + optionalString traceRequestsWithLua ''
          lua_need_request_body on;
          log_by_lua_file ${logByLua};
        '';
      root = "/opt/www/default";

      locations."/frozen_synapse" = {
        extraConfig = ''
          autoindex on;
        '';
      };
    }
    // myUtils.nginxACME domain;

  logByLua = pkgs.writeTextFile {
    name = "request_logger.lua";
    text =
      # lua
      ''
        ngx.log(ngx.ERR, "REQUEST capturing started")
        json = require("json")

        function getval(v, def)
          if v == nil then
            return def
          end
          return v
        end

        local data = {request={}, response={}}

        local req = data["request"]
        local resp = data["response"]
        req["host"] = ngx.var.host
        req["uri"] = ngx.var.uri
        req["headers"] = ngx.req.get_headers()
        req["time"] = ngx.req.start_time()
        req["method"] = ngx.req.get_method()
        req["get_args"] = ngx.req.get_uri_args()

        -- requires "lua_need_request_body on;" but does not seem to work
        -- req["post_args"] = ngx.req.get_post_args()
        -- req["body"] = ngx.var.request_body

        content_type = getval(ngx.var.CONTENT_TYPE, "")

        resp["headers"] = ngx.resp.get_headers()
        resp["status"] = ngx.status
        resp["duration"] = ngx.var.upstream_response_time
        resp["time"] = ngx.now()
        resp["body"] = ngx.var.response_body

        ngx.log(ngx.CRIT, json.encode(data));
      '';
  };

  mailserver = {
    domain = "breitwieser.eu";
    fqdn = "mail.${mailserver.domain}";
  };
in {
  imports = [
    ../../../modules/nixos/server
  ];

  boot.loader.grub = {
    enable = true;
    efiSupport = false;
    devices = [
      "/dev/sda"
      "/dev/sdb"
    ];
  };
  networking.interfaces."enp0s31f6".ipv4.addresses = [
    {
      address = "138.201.204.166";
      # FIXME: The prefix length is commonly, but not always, 24.
      # You should check what the prefix length is for your server
      # by inspecting the netmask in the "IPs" tab of the Hetzner UI.
      # For example, a netmask of 255.255.255.0 means prefix length 24
      # (24 leading 1s), and 255.255.255.192 means prefix length 26
      # (26 leading 1s).
      prefixLength = 26;
    }
  ];
  networking.interfaces."enp0s31f6".ipv6.addresses = [
    {
      address = "2a01:4f8:173:14a0::1";
      prefixLength = 64;
    }
  ];
  networking.defaultGateway = "138.201.204.129";
  networking.defaultGateway6 = {
    address = "fe80::1";
    interface = "enp0s31f6";
  };
  networking.nameservers = ["8.8.8.8" "1.1.1.1" "1.0.0.1"];
  # 1. Disable systemd-resolved
  services.resolved.enable = false;
  # 2. Enable Unbound (DNSSEC validation is enabled by default in NixOS)
  services.unbound = {
    enable = true;
    settings = {
      server = {
        interface = ["127.0.0.1" "::1"];
        access-control = [
          "127.0.0.0/8 allow"
          "::1/128 allow"
        ];
      };
    };
  };
  # 3. Point the system to the local resolver
  networking.resolvconf.useLocalResolver = true;

  my.iwd.enable = false;

  my.gui.enable = false;

  my.nextcloud-client.enable = false;

  # Setuid fusermount3 so rclone's rootless FUSE mounts (gdrive/nextcloud)
  # work. rclone's mount unit resolves fusermount3 via /run/wrappers/bin first.
  security.wrappers.fusermount3 = {
    source = "${pkgs.fuse3}/bin/fusermount3";
    owner = "root";
    group = "root";
    setuid = true;
  };

  my.server = {
    acme.staging = false;
    adminPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIATV2dhRTcF0n4H2cGRixu1q/P8hlsDULqzk1BS1VtxB";
    rootPubkeyEnable = true;
    fail2ban.enable = true;
    gitolite = {
      enable = false; # disabled due to hash error
      hostName = "gitweb.zqnr.de";
      adminPubkey = "<not used since imported>";
    };
    nextcloud = {
      enable = true;
      hostName = "nextcloud.zqnr.de";
    };
  };

  # since nginx is the only consumer of acme certificates, simply add it to the acme group
  # nginx also needs to serve some paths from nextcloud directly
  users.users.nginx.extraGroups = [
    "acme"
    "nextcloud"
  ];

  users.users.vkarasen = {
    isNormalUser = true;
    linger = true; # allow user services (e.g. vaultwarden, backup timer) to run without an active session
    extraGroups = [
      "networkmanager"
      "wheel"
    ];
    shell = pkgs.bash;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOXgwQ23wvtnp8gkh6OUSP1I7SEfBMR4QYePWHhyl6eD default"
    ];
  };

  users.users.obreitwi = {
    extraGroups = ["nextcloud"]; # access files without local webdav mount
  };

  security.acme.certs = builtins.listToAttrs (
    map
    (domain: {
      name = domain;
      value = {
        domain = "*.${domain}";
        email = "admin+acme@${domain}";
        dnsProvider = "hetzner";

        # contains HETZNER_API_KEY=<key>
        environmentFile = "/var/lib/secrets/hetzner_dns.conf";

        postRun = "systemctl restart nginx postfix dovecot";
      };
    })
    [
      "zqnr.de"
      "initialcommit.org"
      "breitwieser.eu"
    ]
  );

  services.nginx = {
    enable = true;

    additionalModules = [pkgs.nginxModules.subsFilter] ++ (lib.optionals traceRequestsWithLua [pkgs.nginxModules.lua]);

    commonHttpConfig = let
      resty = pkgs.lua51Packages.lua-resty-core;
      lrucache = pkgs.lua51Packages.lua-resty-lrucache;
      luaJson = pkgs.fetchFromGitHub {
        owner = "rxi";
        repo = "json.lua";
        rev = "dbf4b2dd2eb7c23be2773c89eb059dadd6436f94";
        sha256 = "16yzbyp296abirl77xk3fw5jqgcjf3frmwxph22sfxam8npkxcq6";
      };
    in
      ''
        map $http_upgrade $connection_upgrade {
          default upgrade;
          ''' close;
        }

        resolver 127.0.0.1 valid=30s;
      ''
      + optionalString traceRequestsWithLua ''
        lua_package_path "${resty}/lib/lua/5.1/?.lua;${lrucache}/lib/lua/5.1/?.lua;${luaJson}/?.lua;;";
      '';

    virtualHosts = {
      "zqnr.de" = nginxDefault "zqnr.de";
      "www.zqnr.de" = nginxDefault "zqnr.de";
      "gentian.zqnr.de" = nginxDefault "zqnr.de";
      "grocy.zqnr.de" = lib.mkMerge [
        (myUtils.nginxACME "zqnr.de")
        {
          locations."/" = {
            # sets host to $host, but we want $proxy_host -> disable
            # proxyPass = "https://grocy.nas.zqnr.de";
            extraConfig =
              commonProxyConfig
              + ''
                set $grocy grocy.nas.zqnr.de;

                proxy_pass https://$grocy;
                proxy_read_timeout 300s;
                proxy_connect_timeout 75s;

                proxy_set_header Host grocy.nas.zqnr.de;
                proxy_set_header X-Real-IP $remote_addr;
                proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                proxy_set_header X-Forwarded-Proto $scheme;

                #proxy_redirect default; # "proxy_redirect default" cannot be used with "proxy_pass" directive with variables
                proxy_redirect https://grocy.nas.zqnr.de/ /;

                proxy_ssl_server_name on;
                proxy_ssl_name grocy.nas.zqnr.de;
                proxy_ssl_session_reuse on;

                proxy_pass_header Authorization;
                proxy_headers_hash_max_size 512;
                proxy_headers_hash_bucket_size 128;

                # prevent compression to allow rewriting
                proxy_set_header Accept-Encoding "";

                subs_filter https://grocy.nas.zqnr.de/ https://grocy.zqnr.de/;
              '';
          };
        }
      ];

      "vault.zqnr.de" = lib.mkMerge [
        (myUtils.nginxACME "zqnr.de")
        {
          locations."/" = {
            extraConfig =
              commonProxyConfig
              + ''
                proxy_pass http://127.0.0.1:8222;

                proxy_set_header Host $host;
                proxy_set_header X-Real-IP $remote_addr;
                proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                proxy_set_header X-Forwarded-Proto $scheme;

                # allow large attachment uploads
                client_max_body_size 128M;

                # WebSocket support (notifications)
                proxy_set_header Upgrade $http_upgrade;
                proxy_set_header Connection $connection_upgrade;
              '';
          };
        }
      ];

      "${mailserver.fqdn}" = myUtils.nginxACME mailserver.domain;

      "initialcommit.org" = nginxDefault "initialcommit.org";
      "www.initialcommit.org" = nginxDefault "initialcommit.org";

      "github.breitwieser.eu" =
        {
          extraConfig = ''
            return 307 "https://github.com/obreitwi/";
          '';
        }
        // myUtils.nginxACME "breitwieser.eu";
      "breitwieser.eu" = nginxDefault "breitwieser.eu";
      "www.breitwieser.eu" = nginxDefault "breitwieser.eu";
    };
  };

  services.postgresql = {
    package = pkgs.postgresql_17;
  };

  services.roundcube = {
    enable = true;
    hostName = mailserver.fqdn; # the nginx vhost
    package = pkgs.roundcube.withPlugins (
      plugins:
        with plugins; [
          # external plugins to be included
          # https://search.nixos.org/packages?query=roundcubePlugins
          persistent_login
        ]
    );
    # activate plugins
    plugins = [
      "persistent_login"
      "managesieve" # built-in
    ];
    dicts = with pkgs.aspellDicts; [
      # https://search.nixos.org/packages?query=aspellDicts
      en
      de
    ];
    maxAttachmentSize = 128;
    extraConfig = ''
      $config['imap_host'] = "ssl://${mailserver.fqdn}";
      $config['smtp_host'] = "ssl://${mailserver.fqdn}";
      $config['smtp_user'] = "%u";
      $config['smtp_pass'] = "%p";

      $config['managesieve_host'] = "tls://${mailserver.fqdn}";
      $config['managesieve_port'] = 4190;
      $config['managesieve_usetls'] = true;
    '';
  };

  # restart nginx every morning at 6:00 to update reverse proxy
  systemd.timers."restart-nginx" = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "06:05";
      Persistent = true;
      Unit = "restart-nginx.service";
    };
  };

  systemd.services."restart-nginx" = {
    script = ''
      set -eu
      ${pkgs.systemd}/bin/systemctl restart nginx.service
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "root";
    };
  };

  mailserver = let
    domains = [
      "breitwieser.eu"
      "initialcommit.org"
      "zqnr.de"
    ];
    acme = myUtils.nginxACME mailserver.domain;
  in {
    enable = true;

    stateVersion = 3;

    fqdn = mailserver.fqdn;
    inherit domains;

    x509.certificateFile = acme.sslCertificate;
    x509.privateKeyFile = acme.sslCertificateKey;

    accounts."oliver@breitwieser.eu" = {
      hashedPasswordFile = "/var/lib/secrets/mail/obreitwi";
      catchAll = domains;
    };

    listeners = {
      pop3.enable = true;
      pop3s.enable = true;
    };
  };

  services.gnome.gcr-ssh-agent.enable = false;

  environment.systemPackages = with pkgs; [
    # should be enabled via home.packages.home-manager.enable, but is not.
    home-manager
    rrsync
  ];

  nix.settings.trusted-users = ["obreitwi" "vkarasen"];
}
