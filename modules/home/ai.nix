# Provider CLIs and shared instructions; authentication and mutable app state
# stay outside Nix. Real instruction files remain editable by the clients.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # The profile path, not the store path: Codex trusts a hook by its hash, so a
  # store path would need re-approval after every rtk update.
  rtk = "${config.home.profileDirectory}/bin/rtk";
  # RTK compacts verbose command output before the agent reads it.
  rtkHook = agent: [
    {
      matcher = "Bash";
      hooks = [
        {
          type = "command";
          command = "${rtk} hook ${agent}";
        }
      ];
    }
  ];
in
{
  home.packages = [ pkgs.rtk ];

  programs.codex = {
    enable = true;
    # Only hooks.json is managed here; config.toml stays Codex's own. Settings
    # it should never override sit in /etc/codex/config.toml (darwin/system.nix).
    hooks.PreToolUse = rtkHook "codex";
  };

  programs.claude-code = {
    enable = true;
    # Merged into the app-writable settings.json; other keys are left alone.
    mutableSettings = true;
    settings = {
      hooks.PreToolUse = rtkHook "claude";
      # Applied by Claude Code itself, so it holds however it is launched (T3
      # Code too); unlike DISABLE_AUTOUPDATER it also blocks `claude update`
      # and `claude install`.
      env.DISABLE_UPDATES = "1";
      # It needs typescript-language-server on PATH; vtsls below replaces it.
      enabledPlugins."typescript-lsp@claude-plugins-official" = false;
    };
    # Store paths, so the servers start whatever PATH the client inherits (T3
    # Code from launchd too). rust-analyzer stays on the marketplace plugin:
    # found on PATH, it follows a project's devShell toolchain.
    lspServers = {
      typescript = {
        command = lib.getExe pkgs.vtsls;
        args = [ "--stdio" ];
        extensionToLanguage = {
          ".ts" = "typescript";
          ".tsx" = "typescriptreact";
          ".mts" = "typescript";
          ".cts" = "typescript";
          ".js" = "javascript";
          ".jsx" = "javascriptreact";
          ".mjs" = "javascript";
          ".cjs" = "javascript";
        };
      };
      python = {
        command = lib.getExe' pkgs.basedpyright "basedpyright-langserver";
        args = [ "--stdio" ];
        extensionToLanguage = {
          ".py" = "python";
          ".pyi" = "python";
        };
        # As in Neovim; basedpyright's own default, recommended, would fill
        # the context with warnings. A project's pyproject.toml still wins.
        settings.basedpyright.analysis.typeCheckingMode = "standard";
      };
      nix = {
        command = lib.getExe pkgs.nixd;
        extensionToLanguage.".nix" = "nix";
      };
    };
  };

  # The global instructions plus ~/AGENTS.md, which agents started in ~ read as
  # project instructions. Edits made through the apps are kept as
  # <file>.hm-backup before replacing.
  home.activation.agentInstructions = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for f in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" "$HOME/AGENTS.md"; do
      if ! cmp -s ${./agents.md} "$f"; then
        if [ -e "$f" ]; then run cp "$f" "$f.hm-backup"; fi
        run install -Dm644 ${./agents.md} "$f"
      fi
    done
  '';
}
