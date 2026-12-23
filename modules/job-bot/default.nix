# Orchestration for the Lean job-bot and the resume build.
#
# The bot's source code lives in its own repository (`job-bot`). This module
# owns only the NixOS side: a scheduled, sandboxed run of the bot binary, with
# optional API credentials decrypted via agenix at activation time.
#
# The binary itself is supplied through `mkononenko.jobBot.package` by the
# host (or by a flake input once the job-bot repository is pinned). Keeping it
# as an option avoids tying this module to a URL or a checkout path that might
# not exist on every host.
#
# Security properties mirror `modules/agent`: no extra privileges, no public
# surface, and secrets come from /run/agenix rather than the Nix store.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.mkononenko.jobBot;
  agenixCfg = config.mkononenko.agenix;

  decryptedSecret = "${agenixCfg.secretsDir}/${cfg.secrets.name}";
  renderedEnvironment = "${agenixCfg.secretsDir}/${cfg.secrets.name}.env";

  renderEnvironment = pkgs.writeShellScript "render-job-bot-environment" ''
    set -euo pipefail
    umask 077
    ${lib.getExe' pkgs.nix "nix"} eval --file ${decryptedSecret} --json \
      | ${lib.getExe' pkgs.jq "jq"} --raw-output 'to_entries[] | "\(.key)=\(.value | @sh)"' \
      > ${renderedEnvironment}
    ${lib.getExe' pkgs.coreutils "chown"} ${cfg.user.name}:${cfg.user.name} ${renderedEnvironment}
    ${lib.getExe' pkgs.coreutils "chmod"} 0400 ${renderedEnvironment}
  '';

  runJobBot = pkgs.writeShellScript "run-job-bot" ''
    set -euo pipefail
    mkdir -p ${cfg.outputDir}
    ${lib.optionalString (cfg.secrets.name != "") ''
      set -a
      . ${renderedEnvironment}
      set +a
    ''}
    exec ${lib.getExe' cfg.package "jobbot"} --output-dir ${cfg.outputDir}
  '';
in
{
  options.mkononenko.jobBot = {
    enable = lib.mkEnableOption "the scheduled Lean job-bot";

    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      example = lib.literalExpression "inputs.job-bot.packages.\${system}.default";
      description = ''
        Package providing the `jobbot` executable.

        Supplied by the host or a flake input; no path to a sibling checkout is
        hard-coded here, so this module evaluates on any host.
      '';
    };

    user = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "jobbot";
        description = "Unprivileged account that runs the bot.";
      };
    };

    outputDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/job-bot/newsletters";
      description = ''
        Directory where generated newsletters are written.

        Re-opened read/write for the service while the rest of the filesystem
        stays read-only.
      '';
    };

    onCalendar = lib.mkOption {
      type = lib.types.str;
      default = "Mon 14:00";
      example = "daily";
      description = ''
        systemd calendar expression for the newsletter timer.
      '';
    };

    secrets = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "job-bot";
        description = ''
          Base name of an optional age secret (without `.age`) holding
          environment variables such as `JEV_API_KEY` and `LLM_API_KEY`.

          Empty by default: the bot runs with no credentials until keys are
          issued. The decrypted file must be an attribute set of strings.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.package != null;
        message = "mkononenko.jobBot.enable requires mkononenko.jobBot.package to be set.";
      }
      {
        assertion = cfg.secrets.name == "" || config.mkononenko.agenix.enable;
        message = "mkononenko.jobBot.secrets requires mkononenko.agenix.enable.";
      }
    ];

    users.groups.${cfg.user.name} = { };
    users.users.${cfg.user.name} = {
      isNormalUser = true;
      group = cfg.user.name;
      home = cfg.outputDir;
      createHome = true;
      shell = pkgs.bash;
    };

    age.secrets = lib.mkIf (cfg.secrets.name != "") {
      ${cfg.secrets.name} = {
        file = ../../secrets/${cfg.secrets.name}.age;
        owner = cfg.user.name;
        group = cfg.user.name;
        mode = "0400";
      };
    };

    systemd.services.job-bot-secrets = lib.mkIf (cfg.secrets.name != "") {
      description = "Render job-bot environment from agenix secret";
      before = [ "job-bot.service" ];
      wantedBy = [ "job-bot.service" ];
      serviceConfig = {
        Type = "oneshot";
        User = "root";
        ExecStart = renderEnvironment;
      };
    };

    systemd.services.job-bot = {
      description = "Generate the formal methods / NYC job newsletter";
      serviceConfig = {
        Type = "oneshot";
        User = cfg.user.name;
        Group = cfg.user.name;
        ExecStart = runJobBot;
        WorkingDirectory = cfg.outputDir;
        StateDirectory = "job-bot";
        ProtectSystem = "strict";
        ProtectHome = "read-only";
        ReadWritePaths = [ cfg.outputDir ];
        PrivateTmp = true;
        PrivateDevices = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_INET6" ];
      };
    };

    systemd.timers.job-bot = {
      description = "Timer for the job-bot newsletter";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.onCalendar;
        Persistent = true;
        Unit = "job-bot.service";
      };
    };
  };
}
