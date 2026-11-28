{ pkgs, ... }: {
  imports = [
    ./shell.nix
    ./git.nix
    ./terminal.nix
    ./dev.nix
    ./vscode.nix
    ./apps.nix
    ./wallpaper
    ./mpv
    ./brave.nix
    ./ai.nix
    ./update.nix
    ./nvim
  ];

  home = {
    stateVersion = "26.05";
    sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
      PAGER = "less";
      # The opt-out many CLIs honour; T3 Code reads it from the login shell.
      DO_NOT_TRACK = "1";
      # Determinate's usage events, which DO_NOT_TRACK does not cover.
      DETSYS_IDS_TELEMETRY = "disabled";
      # Nix owns npm's version; skip its registry poll and upgrade banner.
      NPM_CONFIG_UPDATE_NOTIFIER = "false";
      # Agents and scripts read man pages through pipes, where nvim would wait.
      MANPAGER = toString (
        pkgs.writeShellScript "manpager" ''
          if [ -t 1 ]; then exec nvim +Man!; else exec col -bx; fi
        ''
      );
    };
  };

  # Menu-bar items live in the per-host domain. nix-darwin's typed controlcenter
  # options write it without the host UUID and only as 18 or 24.
  targets.darwin.currentHostDefaults."com.apple.controlcenter" = {
    AirDrop = 24;
    BatteryShowPercentage = true;
    Bluetooth = 24;
    Display = 24;
    FocusModes = 2;
    NowPlaying = 24;
    Sound = 18;
    VoiceControl = 8;
  };

  # Nix's less instead of Apple's 668. The options go to $LESS through lesskey,
  # so they apply to every less, not only $PAGER.
  programs.less = {
    enable = true;
    options = {
      quit-if-one-screen = true;
      RAW-CONTROL-CHARS = true;
      no-init = true;
    };
  };

  programs.zsh = {
    enable = true;
    enableCompletion = false;
    envExtra = "export SHELL_SESSIONS_DISABLE=1";
  };

  xdg.enable = true;
}
