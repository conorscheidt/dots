{
  config,
  lib,
  pkgs,
  ...
}:
let
  username = config.system.primaryUser;
  home = config.users.users.${username}.home;
  appDirectory = config.home-manager.users.${username}.targets.darwin.copyApps.directory;
  hm = app: "${home}/${appDirectory}/${app}.app";
in
{
  programs.fish = {
    enable = true;
    useBabelfish = true;
  };
  environment.shells = [ pkgs.fish ];
  fonts.packages = [ pkgs.nerd-fonts.fira-code ];

  # Codex's system layer, under ~/.codex/config.toml, which stays Codex's own.
  # Nix updates Codex; its startup check would offer npm or brew instead.
  environment.etc."codex/config.toml".text = ''
    check_for_update_on_startup = false

    [analytics]
    enabled = false
  '';

  # No nix-darwin manual, option man pages or GNU info; nixd documents the
  # options in the editor. Man pages of installed programs are unaffected.
  documentation.enable = false;
  programs.info.enable = false;
  # It carries a second, stub system; `nix run nix-darwin#darwin-uninstaller`
  # does the same job should it ever be needed.
  system.tools.darwin-uninstaller.enable = false;

  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };

  networking = {
    knownNetworkServices = [ "Wi-Fi" ];
    dns = [
      "1.1.1.1"
      "1.0.0.1"
    ];
    applicationFirewall = {
      enable = true;
      enableStealthMode = true;
      allowSigned = true;
      allowSignedApp = true;
    };
  };

  system.keyboard = {
    enableKeyMapping = true;
    remapCapsLockToEscape = true;
  };

  # nix-darwin's boot daemon (org.nixos.activate-system) reapplies the mapping,
  # but only once its checks pass; this agent covers a boot where they abort.
  launchd.user.agents.keyboard-remapping.serviceConfig = {
    ProgramArguments = [
      "/usr/bin/hidutil"
      "property"
      "--set"
      (builtins.toJSON { UserKeyMapping = config.system.keyboard.userKeyMapping; })
    ];
    RunAtLoad = true;
  };

  system.defaults = {
    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark";
      _HIHideMenuBar = true;
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true;
      AppleShowScrollBars = "WhenScrolling";
      AppleSpacesSwitchOnActivate = false;
      AppleWindowTabbingMode = "manual";
      AppleEnableSwipeNavigateWithScrolls = true;
      AppleEnableMouseSwipeNavigateWithScrolls = false;
      ApplePressAndHoldEnabled = false;
      AppleKeyboardUIMode = 2;
      KeyRepeat = 1; # 15 ms, below what System Settings offers
      InitialKeyRepeat = 15;
      NSAutomaticCapitalizationEnabled = false;
      NSAutomaticDashSubstitutionEnabled = false;
      NSAutomaticInlinePredictionEnabled = false;
      NSAutomaticPeriodSubstitutionEnabled = false;
      NSAutomaticQuoteSubstitutionEnabled = false;
      NSAutomaticSpellingCorrectionEnabled = false;
      NSAutomaticWindowAnimationsEnabled = false;
      NSDocumentSaveNewDocumentsToCloud = false;
      NSNavPanelExpandedStateForSaveMode = true;
      NSScrollAnimationEnabled = false;
      NSUseAnimatedFocusRing = false;
      NSWindowResizeTime = 0.001;
      NSWindowShouldDragOnGesture = true;
    };

    # The default, set explicitly: nix-darwin never deletes a key it stops managing.
    LaunchServices.LSQuarantine = true;

    dock = {
      autohide = true;
      autohide-delay = 0.0;
      autohide-time-modifier = 0.0;
      expose-group-apps = true;
      launchanim = false;
      minimize-to-application = true;
      mru-spaces = true;
      show-process-indicators = true;
      show-recents = false;
      showDesktopGestureEnabled = false;
      showMissionControlGestureEnabled = true;
      wvous-br-corner = 1;
      persistent-apps = [
        "/Applications/Brave Browser.app"
        "/System/Applications/Messages.app"
        "/System/Applications/Mail.app"
        "/Applications/Slack.app"
        (hm "Spotify")
        (hm "Ghostty")
        (hm "Mixxx")
        "/Applications/T3 Code (Nightly).app"
        "/Applications/ChatGPT.app"
      ];
      persistent-others = [
        {
          folder = {
            path = "${home}/Downloads";
            arrangement = "date-added";
            displayas = "stack";
            showas = "fan";
          };
        }
      ];
    };

    finder = {
      CreateDesktop = false;
      FXDefaultSearchScope = "SCcf";
      FXEnableExtensionChangeWarning = false;
      FXPreferredViewStyle = "Nlsv";
      FXRemoveOldTrashItems = true;
      NewWindowTarget = "Home";
      QuitMenuItem = true;
      ShowPathbar = true;
      ShowStatusBar = true;
      _FXShowPosixPathInTitle = true;
      _FXSortFoldersFirst = true;
    };

    trackpad = {
      Clicking = true;
      FirstClickThreshold = 0;
      SecondClickThreshold = 0;
      TrackpadRightClick = true;
      TrackpadThreeFingerDrag = false;
      TrackpadThreeFingerHorizSwipeGesture = 2;
      TrackpadThreeFingerVertSwipeGesture = 2;
      TrackpadFourFingerHorizSwipeGesture = 2;
      TrackpadFourFingerVertSwipeGesture = 0;
      # No pinch to the Apps view: macOS 27 no longer reads Dock's
      # showLaunchpadGestureEnabled, so the trackpad keys gate it.
      TrackpadFourFingerPinchGesture = 0;
    };

    screencapture = {
      location = "${home}/Pictures/Screenshots";
      disable-shadow = true;
      show-thumbnail = false;
      target = "file";
    };

    loginwindow.GuestEnabled = false;
    desktopservices.DSDontWriteNetworkStores = true;
    spaces.spans-displays = false;
    universalaccess.reduceMotion = false;

    WindowManager = {
      EnableStandardClickToShowDesktop = false;
      EnableTiledWindowMargins = false;
    };

    CustomUserPreferences = {
      # The whole dict is replaced on switch: Nix owns every symbolic hotkey,
      # and omitted ones fall back to Apple's defaults.
      "com.apple.symbolichotkeys".AppleSymbolicHotKeys = {
        # Swap Cmd+Shift+4 (copy to clipboard) and Cmd+Ctrl+Shift+4 (save to file)
        "30" = {
          enabled = true;
          value = {
            parameters = [
              52
              21
              1441792
            ];
            type = "standard";
          };
        };
        "31" = {
          enabled = true;
          value = {
            parameters = [
              52
              21
              1179648
            ];
            type = "standard";
          };
        };
      };

      "com.apple.controlcenter" = {
        "NSStatusItem Preferred Position BentoBox-0" = 255;
        "NSStatusItem Preferred Position Sound" = 306;
        "NSStatusItem Preferred Position WiFi" = 329;
        "NSStatusItem Visible AccessibilityShortcuts" = false;
        "NSStatusItem Visible KeyboardBrightness" = false;
        "NSStatusItem Visible UserSwitcher" = false;
        "NSStatusItem VisibleCC Battery" = true;
        "NSStatusItem VisibleCC BentoBox-0" = true;
        "NSStatusItem VisibleCC Clock" = true;
        "NSStatusItem VisibleCC Sound" = true;
        "NSStatusItem VisibleCC WiFi" = true;
      };

      "com.apple.Spotlight".orderedItems = [
        {
          enabled = true;
          name = "APPLICATIONS";
        }
        {
          enabled = true;
          name = "SYSTEM_PREFS";
        }
        {
          enabled = true;
          name = "MENU_EXPRESSION";
        }
        {
          enabled = true;
          name = "MENU_CONVERSION";
        }
        {
          enabled = true;
          name = "DIRECTORIES";
        }
        {
          enabled = true;
          name = "PDF";
        }
        {
          enabled = false;
          name = "DOCUMENTS";
        }
        {
          enabled = false;
          name = "MESSAGES";
        }
        {
          enabled = false;
          name = "CONTACT";
        }
        {
          enabled = false;
          name = "EVENT_TODO";
        }
        {
          enabled = false;
          name = "IMAGES";
        }
        {
          enabled = false;
          name = "BOOKMARKS";
        }
        {
          enabled = false;
          name = "MUSIC";
        }
        {
          enabled = false;
          name = "MOVIES";
        }
        {
          enabled = false;
          name = "FONTS";
        }
        {
          enabled = false;
          name = "PRESENTATIONS";
        }
        {
          enabled = false;
          name = "SPREADSHEETS";
        }
        {
          enabled = false;
          name = "SOURCE";
        }
        {
          enabled = false;
          name = "MENU_DEFINITION";
        }
        {
          enabled = false;
          name = "MENU_OTHER";
        }
        {
          enabled = false;
          name = "MENU_SPOTLIGHT_SUGGESTIONS";
        }
        {
          enabled = false;
          name = "MENU_WEBSEARCH";
        }
        {
          enabled = false;
          name = "TIPS";
        }
      ];

      "com.apple.AdLib".allowApplePersonalizedAdvertising = false;
      # 2 = declined: Help Apple Improve Search, Improve Siri & Dictation.
      "com.apple.assistant.support" = {
        "Search Queries Data Sharing Status" = 2;
        "Siri Data Sharing Opt-In Status" = 2;
      };
      "com.apple.dock".workspaces-edge-delay = 0.0;

      # The typed trackpad option covers four fingers only.
      "com.apple.AppleMultitouchTrackpad".TrackpadFiveFingerPinchGesture = 0;
      "com.apple.driver.AppleBluetoothMultitouch.trackpad".TrackpadFiveFingerPinchGesture = 0;

      # Finder's window and Get Info zooms, and Quick Look's open and close.
      "com.apple.finder".DisableAllAnimations = true;
      NSGlobalDomain.QLPanelAnimationDuration = 0.0;
    };
  };

  system.activationScripts.postActivation.text = ''
    # Apply symbolic hotkeys to the running session (nix-darwin only writes the plist).
    launchctl asuser "$(id -u -- ${lib.escapeShellArg username})" sudo --user=${lib.escapeShellArg username} -- \
      /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u || true

    install -d -o ${lib.escapeShellArg username} -g staff ${lib.escapeShellArg "${home}/Pictures/Screenshots"}

    # Never index the /nix store volume
    if [ -d /nix ]; then
      touch /nix/.metadata_never_index 2>/dev/null || true
      /usr/bin/mdutil -i off /nix >/dev/null 2>&1 || true
    fi

    for vol in / /System/Volumes/Data; do
      if ! /usr/bin/mdutil -s "$vol" | grep -q 'Indexing enabled'; then
        /usr/bin/mdutil -i on "$vol" >/dev/null 2>&1 || true
      fi
    done
  '';
}
