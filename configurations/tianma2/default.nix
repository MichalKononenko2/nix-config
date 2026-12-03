# Tianma 2: headless Hetzner VPS running the OpenCode agent.
#
# Composition only. Everything reusable lives in `modules/`; the facts about
# this machine live in `hosts/tianma2/` and `networking.nix`.
{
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
  };

  networking.hostName = "tianma-2";
  networking.domain = "";

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  services.openssh.enable = true;

  # The agent user is owned by modules/agent, not declared here.
  system.stateVersion = "26.05";
}
