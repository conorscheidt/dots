{
  lib,
  pkgs,
  ...
}:
{
  programs.vscode = {
    enable = true;
    profiles.default = {
      enableUpdateCheck = false;
      extensions =
        (with pkgs.vscode-extensions; [
          asvetliakov.vscode-neovim
          charliermarsh.ruff
          ms-python.debugpy
          ms-python.python
          ms-python.vscode-pylance
          ms-toolsai.jupyter
          ms-toolsai.jupyter-keymap
          ms-toolsai.jupyter-renderers
          sainnhe.gruvbox-material
          tamasfe.even-better-toml
        ])
        # nixpkgs lags this one.
        ++
          lib.warnIf (lib.versionAtLeast pkgs.vscode-extensions.ms-python.vscode-python-envs.version "1.44.0")
            "vscode-python-envs: nixpkgs has ${pkgs.vscode-extensions.ms-python.vscode-python-envs.version}; take it from pkgs.vscode-extensions in modules/home/vscode.nix"
            (
              pkgs.vscode-utils.extensionsFromVscodeMarketplace [
                {
                  name = "vscode-python-envs";
                  publisher = "ms-python";
                  version = "1.44.0";
                  arch = "darwin-arm64";
                  hash = "sha256-kb01n9TIyIS989URzKhi8C2xNS3y4SYo6wLADNmx+v4=";
                }
              ]
            );
      # settings.json is edited in the app. Each switch merges these keys over
      # it, so only what Nix must enforce lives here: privacy, extensions
      # (pinned above), and paths into the Nix store.
      mutableUserSettings = true;
      userSettings = {
        "telemetry.telemetryLevel" = "off";
        "telemetry.feedback.enabled" = false;
        "workbench.enableExperiments" = false;
        "workbench.settings.enableNaturalLanguageSearch" = false;
        "extensions.autoUpdate" = false;
        "extensions.ignoreRecommendations" = true;
        "terminal.integrated.profiles.osx".fish = {
          path = lib.getExe pkgs.fish;
          args = [ "--login" ];
        };
        "terminal.integrated.defaultProfile.osx" = "fish";
        "terminal.integrated.automationProfile.osx".path = "/bin/sh";
        "vscode-neovim.neovimExecutablePaths.darwin" = lib.getExe pkgs.neovim-unwrapped;
        "vscode-neovim.neovimClean" = true;
      };
    };
  };
}
