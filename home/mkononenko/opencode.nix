# OpenCode user configuration.
#
# Only the declarative entries are managed here. OpenCode writes
# `service.json` (the server password) and installs plugins into
# `~/.config/opencode/package.json` / `node_modules`, so the directory itself
# must stay unmanaged; these are individual symlinks into the store.
{
  xdg.configFile = {
    "opencode/opencode.jsonc".source = ./opencode/opencode.jsonc;
    "opencode/skills".source = ./opencode/skills;
  };
}
