# A headless OpenCode agent.
#
# The security properties this module is built around, in order:
#
#   1. No privilege. The `agent` account is declared without a single
#      supplementary group: no `wheel`, no `docker`, no `networkmanager`. There
#      is deliberately no option to add groups, because the only thing this
#      account needs to do is run OpenCode.
#   2. No public surface. OpenCode binds to loopback and is reached through
#      `tailscale serve`, so the tailnet is the authentication boundary.
#   3. A second lock on the same door. `OPENCODE_SERVER_PASSWORD` comes from the
#      age secret, so even something running on the host, or a `tailscale serve`
#      forwarding more widely than intended, still has to authenticate.
#   4. Nothing to steal. Provider credentials are decrypted into `/run/agenix`
#      and converted to an EnvironmentFile there, so they never appear in the
#      Nix store, in the account's home directory, or in this repository.
#
# What this module deliberately does NOT do is set `MemoryDenyWriteExecute` or a
# `SystemCallFilter`. OpenCode is a Bun program and Bun JIT-compiles at runtime,
# which needs writable-executable memory. Either option produces a unit that
# starts cleanly and then dies on the first request, which is a far more
# expensive failure than a slightly wider syscall surface.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.mkononenko.agent;
  agenixCfg = config.mkononenko.agenix;

  # Where agenix leaves the decrypted, Nix-format secret.
  decryptedSecret = "${agenixCfg.secretsDir}/${cfg.secrets.name}";

  # opencode.json, generated rather than left to an unmanaged file in the
  # agent's home. An unmanaged ~/.config/opencode/opencode.json would be
  # invisible to review and impossible to reproduce on a rebuild.
  opencodeConfig = pkgs.writeText "opencode.json" (
    builtins.toJSON (
      {
        "$schema" = "https://opencode.ai/config.json";
        # The service account must not be phoning home to update itself.
        autoupdate = false;
        # Sessions stay on the box.
        share = "disabled";
      }
      // cfg.opencode.config
    )
  );

  # agenix decrypts a Nix attribute set; a process environment is a flat map of
  # strings. This is the bridge, and it has to run on the host because the
  # contents are encrypted: nothing here can read them at build time.
  #
  # The output is a *shell* file, sourced by runAgent below, not a systemd
  # EnvironmentFile. systemd's parser requires values to be quoted in its own
  # dialect, and a generated password can contain spaces, quotes and
  # backslashes. `jq @sh` quotes for the shell instead, and `source` has no
  # surprises.
  renderedEnvironment = "${agenixCfg.secretsDir}/${cfg.secrets.name}.env";
  renderSecret = name:
    let
      src = "${agenixCfg.secretsDir}/${name}";
      out = "${agenixCfg.secretsDir}/${name}.env";
    in
    ''
      umask 077
      ${lib.getExe' pkgs.nix "nix"} eval --file ${src} --json \
        | ${lib.getExe' pkgs.jq "jq"} --raw-output 'to_entries[] | "\(.key)=\(.value | @sh)"' \
        > ${out}
      ${lib.getExe' pkgs.coreutils "chown"} ${cfg.user.name}:${cfg.user.name} ${out}
      ${lib.getExe' pkgs.coreutils "chmod"} 0400 ${out}
    '';

  renderEnvironment = pkgs.writeShellScript "render-agent-environment" ''
    set -euo pipefail
    ${renderSecret cfg.secrets.name}
    ${lib.concatMapStringsSep "\n" renderSecret cfg.secrets.extraNames}
  '';

  # Sourcing a file of exports requires a shell, so opencode is exec'd from one
  # rather than being the unit's direct ExecStart.
  runAgent = pkgs.writeShellScript "run-opencode" ''
    set -euo pipefail
    set -a
    . ${renderedEnvironment}
    ${lib.concatMapStringsSep "\n" (name: ". ${agenixCfg.secretsDir}/${name}.env") cfg.secrets.extraNames}
    set +a
    exec ${lib.getExe' pkgs.opencode "opencode"} \
      serve \
      --hostname 127.0.0.1 \
      --port ${toString cfg.opencode.port} \
      "$@"
  '';
in
{
  options.mkononenko.agent = {
    enable = lib.mkEnableOption "the headless OpenCode agent";

    user = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "agent";
        example = "agent";
        description = ''
          Account the service runs as.

          The name is configurable, but nothing else about the account is:
          it has no supplementary groups, so changing the name cannot
          accidentally grant it privilege.
        '';
      };

      home = lib.mkOption {
        type = lib.types.str;
        default = "/home/agent";
        description = "Home directory for the agent account.";
      };

      description = lib.mkOption {
        type = lib.types.str;
        default = "OpenCode agent";
        description = "GECOS description for the agent account.";
      };

      shell = lib.mkOption {
        type = lib.types.package;
        default = pkgs.bash;
        description = "Login shell for the agent account.";
      };
    };

    opencode = {
      port = lib.mkOption {
        type = lib.types.port;
        default = 4096;
        example = 4096;
        description = ''
          Loopback port the OpenCode server listens on.

          The hostname is hard-coded to `127.0.0.1` and is not an option.
          Binding this to a routable address would put an authenticated but
          internet-reachable agent on the network, which is exactly the mistake
          this module exists to prevent.
        '';
      };

      config = lib.mkOption {
        type = lib.types.attrs;
        default = { };
        example = lib.literalExpression ''
          {
            model = "anthropic/claude-sonnet-4-5";
            permission = { edit = "ask"; bash = "ask"; };
          }
        '';
        description = ''
          Contents of the agent's `opencode.json`, as a Nix attribute set,
          merged over the defaults.

          Written into the state directory at start-up. Because it is a Nix
          value it is reviewable and reproducible; because the account is not a
          home-manager user, a dotfile in its home would be neither.
        '';
      };
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = cfg.user.home;
      defaultText = lib.literalExpression "config.mkononenko.agent.user.home";
      example = "/home/agent";
      description = ''
        Writable state directory: config, session database and logs.

        Also used as the service's `HOME` and working directory, so OpenCode's
        XDG lookups and any files created by tool calls stay in the account's
        home by default. Set this to another path only when the state must
        live outside the home; the unit re-opens this path for writing and
        leaves the rest of `/home` read-only.
      '';
    };

    tailscale = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Join the tailnet. This is both what makes the agent reachable and
          what keeps it off the public internet.
        '';
      };

      serveCommand = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "tailscale serve --bg ${toString cfg.opencode.port}";
        example = "tailscale serve --bg ${toString cfg.opencode.port}";
        description = ''
          The `tailscale serve` invocation needed to reach the agent, recorded
          in documentation only.

          Not applied by this module: a persistent `tailscale serve` is state on
          the node, not a NixOS setting, and declaring it in the configuration
          tends to fight with `tailscale serve reset` and with the ACLs that
          actually decide who may connect.
        '';
      };
    };

    secrets = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "agent";
        example = "agent";
        description = ''
          Base name of the age secret holding provider credentials and the
          server password, without the `.nix`/`.age` extension.

          The decrypted file must be an attribute set of strings, one per
          environment variable. See secrets/README.md.
        '';
      };

      extraNames = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "agent-github" ];
        description = ''
          Additional agenix secrets to render and source as environment files.
          Each must decrypt to a Nix attribute set of strings (same format as
          `mkononenko.agent.secrets.name`). Use this for repo-scoped tokens
          or API keys that should stay separate from provider credentials.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.mkononenko.agenix.enable;
        message = ''
          mkononenko.agent requires mkononenko.agenix. The agent needs provider
          credentials, and there is no supported way to pass them as ordinary
          NixOS options without putting them in the Nix store where every build
          can read them.
        '';
      }
    ];

    # A dedicated primary group for the service account. Without this,
    # isNormalUser defaults the group to `users`, while the secret and the
    # systemd unit below both refer to a group named after the user.
    users.groups.${cfg.user.name} = { };

    users.users.${cfg.user.name} = {
      isNormalUser = true;
      group = cfg.user.name;
      description = cfg.user.description;
      home = cfg.user.home;
      createHome = true;
      shell = cfg.user.shell;
      # Intentionally no extraGroups. See the note at the top of this file.
    };

    services.tailscale = lib.mkIf cfg.tailscale.enable {
      enable = true;
      useRoutingFeatures = "client";
    };

    # The encrypted secret. agenix decrypts it during activation, into
    # /run/agenix, owned by the agent and unreadable by anyone else.
    age.secrets.${cfg.secrets.name} = {
      file = ../../secrets/${cfg.secrets.name}.age;
      owner = cfg.user.name;
      group = cfg.user.name;
      mode = "0400";
      # Keep the default `symlink = true`. agenix writes the decrypted file
      # into /run/agenix.d/<generation> and makes /run/agenix a symlink to that
      # directory, so the secret itself is still a real file on tmpfs rather
      # than a symlink into the Nix store. Setting this to false makes agenix
      # create /run/agenix as a real directory and then fail to replace it with
      # the generation symlink.
    };

    # Flatten the decrypted Nix attrset into a sourceable environment file.
    systemd.services.opencode-secrets = {
      description = "Render agent credentials into a sourceable environment file";
      before = [ "opencode.service" ];
      wantedBy = [ "opencode.service" ];
      serviceConfig = {
        Type = "oneshot";
        # writeShellScript emits an executable file, not a package with bin/.
        ExecStart = renderEnvironment;
      };
    };

    # Seed the generated config into the state directory.
    systemd.services.opencode-config = {
      description = "Install the generated opencode.json";
      before = [ "opencode.service" ];
      wantedBy = [ "opencode.service" ];
      serviceConfig = {
        Type = "oneshot";
        # Run as the service account so the generated file in the agent's home
        # is owned by the agent, not root. This unit only reads from the Nix
        # store and writes into cfg.stateDir.
        User = cfg.user.name;
        Group = cfg.user.name;
        ExecStart = lib.escapeShellArgs [
          (lib.getExe' pkgs.coreutils "install")
          "-D"
          "-m0644"
          "${opencodeConfig}"
          "${cfg.stateDir}/.config/opencode/opencode.json"
        ];
      };
    };

    systemd.services.opencode = {
      description = "OpenCode agent";
      documentation = [ "https://opencode.ai/docs/server/" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user.name;
        Group = cfg.user.name;
        WorkingDirectory = cfg.stateDir;

        # HOME inside the state directory, so XDG config and data lookups stay
        # inside the directory the service is allowed to write to.
        Environment = [
          "HOME=${cfg.stateDir}"
          "XDG_CACHE_HOME=${cfg.stateDir}/.cache"
          "XDG_DATA_HOME=${cfg.stateDir}/.local/share"
          "XDG_CONFIG_HOME=${cfg.stateDir}/.config"
          "OPENCODE_DISABLE_AUTOUPDATE=1"
        ];

        # Credentials are sourced from ${renderedEnvironment} by the wrapper
        # rather than declared as an EnvironmentFile, so they are not part of
        # the unit's declared environment and do not show up in
        # `systemctl show`.
        ExecStart = runAgent;

        Restart = "on-failure";
        RestartSec = "5s";

        # No StateDirectory=: systemd can only place those under /var/lib, but
        # stateDir defaults to the account's home. The tmpfiles rule below
        # creates it for any configured stateDir.
        ReadWritePaths = [ cfg.stateDir ];

        # Hardening. No MemoryDenyWriteExecute and no SystemCallFilter, both
        # because Bun needs writable-executable memory. See the file header.
        NoNewPrivileges = true;
        CapabilityBoundingSet = [ ];
        AmbientCapabilities = [ ];
        ProtectSystem = "strict";
        # /home has to stay visible when the state directory lives there.
        # ReadWritePaths is nested inside this read-only mount, so only
        # cfg.stateDir is writable; the rest of /home stays read-only. Keep
        # home fully hidden when the state directory is elsewhere.
        ProtectHome = if lib.hasPrefix "/home/" cfg.stateDir then "read-only" else true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        RemoveIPC = true;
        # Loopback and the tailnet. AF_UNIX is required for the
        # EnvironmentFile and for Bun's own IPC.
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        SystemCallArchitectures = "native";
      };
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.stateDir} 0750 ${cfg.user.name} ${cfg.user.name} -"
    ];
  };
}
