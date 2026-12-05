# Copyright (c) 2019-2024, see AUTHORS. Licensed under MIT License, see LICENSE.

# Inspired by
# https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/config/networking.nix
# (Copyright (c) 2003-2023 Eelco Dolstra and the Nixpkgs/NixOS contributors,
#  licensed under MIT License as well)

{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.networking;

  localhostMultiple = any (elem "localhost") (attrValues (removeAttrs cfg.hosts [ "127.0.0.1" "::1" ]));

  # The launcher keeps this file in step with the DNS servers of Android's active network
  # (`launcherctl dns` shows it). It sits under the launcher's $PREFIX/etc, which proot shows
  # as /etc, so it lives outside the store and survives every switch.
  androidResolvConf = "/etc/android-dns/resolv.conf";

  staticResolvConf = concatMapStrings (ns: "nameserver ${ns}\n") cfg.nameservers;
in

{

  ###### interface

  options.networking = {

    hosts = lib.mkOption {
      type = types.attrsOf (types.listOf types.str);
      default = { };
      example = literalExpression ''
        {
          "127.0.0.1" = [ "foo.bar.baz" ];
          "192.168.0.2" = [ "fileserver.local" "nameserver.local" ];
        };
      '';
      description = ''
        Locally defined maps of hostnames to IP addresses.
      '';
    };

    hostFiles = lib.mkOption {
      type = types.listOf types.path;
      defaultText = literalMD "Hosts from {option}`networking.hosts` and {option}`networking.extraHosts`";
      example = literalExpression ''[ "''${pkgs.my-blocklist-package}/share/my-blocklist/hosts" ]'';
      description = ''
        Files that should be concatenated together to form {file}`/etc/hosts`.
      '';
    };

    useAndroidDns = lib.mkOption {
      type = types.bool;
      default = true;
      description = ''
        Whether {file}`/etc/resolv.conf` follows the DNS servers and search domains of
        Android's active network (Wi-Fi, mobile data or VPN). The launcher rewrites the file
        when the network changes; `launcherctl dns sync` refreshes it by hand. When Android's
        Private DNS is set to a provider hostname, the launcher keeps the previous servers
        rather than send lookups unencrypted.

        Set to `false` to use {option}`networking.nameservers` instead.
      '';
    };

    nameservers = lib.mkOption {
      type = types.listOf types.str;
      default = [ "1.1.1.1" "8.8.8.8" ];
      example = [ "9.9.9.9" ];
      description = ''
        DNS servers for {file}`/etc/resolv.conf` when {option}`networking.useAndroidDns` is
        off, and the servers used until the launcher has written the network's own.
      '';
    };

    resolvConfFallback = lib.mkOption {
      type = types.str;
      readOnly = true;
      internal = true;
      description = "Text written to the Android DNS file when it is missing or empty.";
    };

    extraHosts = lib.mkOption {
      type = types.lines;
      default = "";
      example = "192.168.0.1 lanlocalhost";
      description = ''
        Additional verbatim entries to be appended to {file}`/etc/hosts`.
        For adding hosts from derivation results, use {option}`networking.hostFiles` instead.
      '';
    };

  };


  ###### implementation

  config = {

    assertions = [{
      assertion = !localhostMultiple;
      message = ''
        `networking.hosts` maps "localhost" to something other than "127.0.0.1"
        or "::1". This will break some applications. Please use
        `networking.extraHosts` if you really want to add such a mapping.
      '';
    }];

    networking.hostFiles =
      let
        localhostHosts = pkgs.writeText "localhost-hosts" ''
          127.0.0.1 localhost
          ::1 localhost
        '';
        stringHosts =
          let
            oneToString = set: ip: ip + " " + concatStringsSep " " set.${ip} + "\n";
            allToString = set: concatMapStrings (oneToString set) (attrNames set);
          in
          pkgs.writeText "string-hosts" (allToString (filterAttrs (_: v: v != [ ]) cfg.hosts));
        extraHosts = pkgs.writeText "extra-hosts" cfg.extraHosts;
      in
      mkBefore [ localhostHosts stringHosts extraHosts ];

    environment.etc = {
      # /etc/services: TCP/UDP port assignments.
      services.source = pkgs.iana-etc + "/etc/services";

      # /etc/protocols: IP protocol numbers.
      protocols.source = pkgs.iana-etc + "/etc/protocols";

      # /etc/hosts: Hostname-to-IP mappings.
      hosts.source = pkgs.concatText "hosts" cfg.hostFiles;

      "resolv.conf" =
        if cfg.useAndroidDns
        then { source = androidResolvConf; }
        else { text = staticResolvConf; };
    };

    networking.resolvConfFallback = staticResolvConf;

    # A config switched on a launcher too old to write the file still resolves names.
    build.activation = mkIf cfg.useAndroidDns {
      seedAndroidResolvConf = ''
        if ! test -s ${androidResolvConf}; then
          $DRY_RUN_CMD mkdir $VERBOSE_ARG --parents ${dirOf androidResolvConf}
          $DRY_RUN_CMD cp $VERBOSE_ARG ${pkgs.writeText "resolv.conf-fallback" staticResolvConf} ${androidResolvConf}
          $DRY_RUN_CMD chmod $VERBOSE_ARG u+w ${androidResolvConf}
        fi
      '';
    };

  };

}
