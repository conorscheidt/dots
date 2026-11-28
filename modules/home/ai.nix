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
  # Sessions run without permission prompts, and a hook is the one thing that
  # still asks there: every call to the account's mail and Drive needs a yes.
  askFirst = pkgs.writeText "ask.json" (
    builtins.toJSON {
      hookSpecificOutput = {
        hookEventName = "PreToolUse";
        permissionDecision = "ask";
        permissionDecisionReason = "Mail and Drive need approval";
      };
    }
  );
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
      hooks.PreToolUse = rtkHook "claude" ++ [
        {
          matcher = "mcp__claude_ai_(Gmail|Google_Drive)__.*";
          hooks = [
            {
              type = "command";
              command = "/bin/cat ${askFirst}";
            }
          ];
        }
      ];
      # Applied by Claude Code itself, so they hold however it is launched (T3
      # Code too).
      env = {
        # Unlike DISABLE_AUTOUPDATER, which the nixpkgs wrapper already sets,
        # it also blocks `claude update` and `claude install`.
        DISABLE_UPDATES = "1";
        # No analytics, crash reports, feedback uploads or surveys. Not
        # CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: that one also blocks the
        # usage endpoint, and T3 Code reads its limit bars through the CLI.
        DISABLE_TELEMETRY = "1";
        DO_NOT_TRACK = "1";
        DISABLE_ERROR_REPORTING = "1";
        DISABLE_FEEDBACK_COMMAND = "1";
        CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
      };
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

  # mutableSettings only adds and replaces keys, so a variable set by hand
  # outlives its removal here. This one must stay unset (see env above).
  home.activation.claudeCodeUsage = lib.hm.dag.entryAfter [ "claudeCodeSettings" ] ''
    f="$HOME/.claude/settings.json"
    if [ -e "$f" ] && cleaned=$(${lib.getExe pkgs.jq} -e 'select(.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC != null) | del(.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC)' "$f" 2>/dev/null); then
      [[ -v DRY_RUN ]] || printf '%s\n' "$cleaned" > "$f"
    fi
  '';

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
