# Tianma 2: headless Hetzner VPS running the OpenCode agent.
#
# Composition only. Everything reusable lives in `modules/`; the facts about
# this machine live in `hosts/tianma2/` and `networking.nix`.
{
  config,
  pkgs,
  ...
}:

{
  imports = [
    ../../hosts/tianma2
    # Static address, gateway and interface MAC captured from the VPS.
    ./networking.nix
  ];

  mkononenko.server = {
    enable = true;
    zramSwap.enable = true;
    ssh.authorizedKeys = [
      # https://github.com/MichalKononenko2.keys
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOefZFAWHuM2NJoeP2Jyr2CNw+phDH1xrrAruTQ7k4bj michalkononenko@gmail.com"
    ];
  };

  # OpenCode needs provider credentials. agenix decrypts them on the host with
  # the SSH host key listed in secrets/agenix-rules.nix, so no plaintext key is
  # ever stored in the Nix store or in this repository.
  mkononenko.agenix.enable = true;
  mkononenko.agent = {
    enable = true;

    # A free OpenCode model, so the agent answers without any provider key.
    # Without this, the server falls back to a *paid* default that fails
    # authentication while OPENROUTER_API_KEY is still a placeholder.
    # To switch to a paid provider, put its key in secrets/agent.nix and set
    # this to e.g. "openrouter/anthropic/claude-sonnet-5.5".
    opencode.config.model = "opencode/big-pickle";

    # Extra env secrets rendered/sourced alongside agent.env (Nix attrset of strings).
    # agent-jev-key provides TYPESAFE_API_KEY / JEV_API_KEY for Jev ranking so
    # credentials are never pasted into an interactive shell (and its history).
    secrets.extraNames = [ "agent-github-token" "agent-jev-key" ];
  };

  networking.hostName = "tianma-2";
  networking.domain = "";

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  services.openssh.enable = true;

  # GitHub access for the agent (resume + job-bot). Private keys/tokens are agenix secrets.
  programs.ssh.knownHosts.github = {
    hostNames = [ "github.com" "ssh.github.com" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqklfbNFrr+WLZ+FD4e+6tE2+0";
  };

  age.secrets.agent-github-resume-key = {
    file = ../../secrets/agent-github-resume-key.age;
    owner = "agent";
    group = "agent";
    mode = "0400";
  };
  age.secrets.agent-github-jobbot-key = {
    file = ../../secrets/agent-github-jobbot-key.age;
    owner = "agent";
    group = "agent";
    mode = "0400";
  };
  age.secrets.agent-github-token = {
    file = ../../secrets/agent-github-token.age;
    owner = "agent";
    group = "agent";
    mode = "0400";
  };
  age.secrets.agent-jev-key = {
    file = ../../secrets/agent-jev-key.age;
    owner = "agent";
    group = "agent";
    mode = "0400";
  };

  # Install repo-scoped SSH keys for the agent account.
  # Use per-repo host aliases to avoid deploy-key ambiguity.
  systemd.services.agent-github-ssh = {
    description = "Install GitHub SSH keys/config for agent";
    before = [ "opencode.service" ];
    wantedBy = [ "opencode.service" ];
    serviceConfig = {
      Type = "oneshot";
      User = "agent";
      Group = "agent";
      ExecStart = pkgs.writeShellScript "install-agent-github-ssh" ''
        set -euo pipefail
        install -d -m 0700 /home/agent/.ssh
        install -m 0600 ${config.age.secrets.agent-github-resume-key.path} /home/agent/.ssh/id_ed25519_resume
        install -m 0600 ${config.age.secrets.agent-github-jobbot-key.path} /home/agent/.ssh/id_ed25519_jobbot
        cat > /home/agent/.ssh/config <<'CFG'
Host github.com-resume
  HostName github.com
  User git
  IdentitiesOnly yes
  IdentityFile /home/agent/.ssh/id_ed25519_resume

Host github.com-jobbot
  HostName github.com
  User git
  IdentitiesOnly yes
  IdentityFile /home/agent/.ssh/id_ed25519_jobbot
CFG
        chmod 0600 /home/agent/.ssh/config
      '';
    };
  };

  environment.systemPackages = [
    pkgs.git
    pkgs.openssh
    pkgs.gh
  ];

  # The agent user is owned by modules/agent, not declared here.
  system.stateVersion = "26.05";
}
