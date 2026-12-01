# VS Code for Jupyter notebooks in uv projects; everything else is Neovim.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  c = import ../theme.nix;

  # vscode-neovim's Neovim: the motions Neovim uses, and keys into VS Code.
  nvim =
    (inputs.nixvim.lib.evalNixvim {
      modules = [
        {
          nixpkgs.pkgs = pkgs;
          inherit (config.programs.nixvim) package;
        }
        ./nvim/motions.nix
        ./vscode/nvim.nix
      ];
    }).config.build.package;

  # The extension generates its theme from gruvboxMaterial.* settings at
  # startup, into its own read-only directory. Generated here from theme.nix
  # instead, it is a plain theme with nothing to activate.
  gruvbox-material = pkgs.vscode-extensions.sainnhe.gruvbox-material.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
      pkgs.jq
      pkgs.nodejs-slim
    ];
    postInstall = (old.postInstall or "") + ''
      ext=$out/share/vscode/extensions/sainnhe.gruvbox-material
      mkdir -p "$TMPDIR/stub/vscode"
      echo 'module.exports = {};' > "$TMPDIR/stub/vscode/index.js"
      NODE_PATH="$TMPDIR/stub" node -e '
        const [ext, bg] = process.argv.slice(1);
        const Utils = require(ext + "/dist/utils.js").default;
        const { dark } = new Utils().getThemeData({
          darkContrast: "medium", darkPalette: "material", darkWorkbench: "material",
          darkCursor: "orange", darkSelection: "grey", italicKeywords: true, italicComments: true,
          colorfulSyntax: false, highContrast: false, diagnosticTextBackgroundOpacity: "0%",
          lightContrast: "medium", lightPalette: "material", lightWorkbench: "material",
          lightCursor: "black", lightSelection: "grey",
        });
        // The VS Code port is one step off the palette everything else uses.
        const json = JSON.stringify(dark, null, 2).replaceAll("#292828", bg);
        require("fs").writeFileSync(ext + "/themes/gruvbox-material-dark.json", json);
      ' "$ext" ${lib.escapeShellArg c.bg0}
      jq 'del(.main, .browser, .activationEvents)' "$ext/package.json" > package.json
      mv package.json "$ext/package.json"
    '';
  });
in
{
  programs.vscode = {
    enable = true;
    # Only Nix installs extensions.
    mutableExtensionsDir = false;
    profiles.default = {
      enableUpdateCheck = false;
      enableExtensionUpdateCheck = false;
      extensions =
        (with pkgs.vscode-extensions; [
          asvetliakov.vscode-neovim
          charliermarsh.ruff
          detachhead.basedpyright
          ms-python.python
          ms-toolsai.jupyter
          # Tags drive the lab-report PDF export.
          ms-toolsai.vscode-jupyter-cell-tags
          tombi-toml.tombi
          tomoki1207.pdf
        ])
        ++ [ gruvbox-material ]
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
      # (pinned above), the tools Neovim shares, and theme.nix's colours.
      mutableUserSettings = true;
      userSettings = {
        "telemetry.telemetryLevel" = "off";
        "telemetry.feedback.enabled" = false;
        "workbench.enableExperiments" = false;
        "workbench.settings.enableNaturalLanguageSearch" = false;
        "python.experiments.enabled" = false;
        "jupyter.experiments.enabled" = false;
        # Copilot chat, agents and inline suggestions. A project opts back in
        # with false in its .vscode/settings.json.
        "chat.disableAIFeatures" = true;
        "update.showReleaseNotes" = false;
        "update.showOutdatedBuildReminder" = false;
        "workbench.cloudChanges.autoResume" = "off";
        "workbench.cloudChanges.continueOn" = "off";
        "markdown.experimental.richLinks.enabled" = false;
        "json.schemaDownload.enable" = false;
        "js/ts.tsserver.automaticTypeAcquisition.enabled" = false;
        "extensions.autoUpdate" = "off";
        "extensions.ignoreRecommendations" = true;

        "terminal.integrated.profiles.osx".fish = {
          path = lib.getExe pkgs.fish;
          args = [ "--login" ];
        };
        "terminal.integrated.defaultProfile.osx" = "fish";
        "terminal.integrated.automationProfile.osx".path = "/bin/sh";
        "vscode-neovim.neovimExecutablePaths.darwin" = lib.getExe nvim;
        "vscode-neovim.neovimClean" = false;
        # As in Neovim (nvim/lsp.nix, nvim/format.nix). A project's
        # [tool.pyright] still decides its own mode; the extension's default,
        # "recommended", buries notebooks in pandas warnings.
        "basedpyright.analysis.typeCheckingMode" = "standard";
        # Without Pylance, the Python extension's "Default" means Jedi, which
        # nixpkgs doesn't ship.
        "python.languageServer" = "None";
        "basedpyright.disableOrganizeImports" = true;
        "tombi.path" = lib.getExe pkgs.tombi;

        # The theme leaves code cells and outputs on the page background.
        "workbench.colorCustomizations"."[Gruvbox Material Dark]" = {
          "notebook.cellEditorBackground" = c.bg1;
          "notebook.outputContainerBackgroundColor" = "#00000000";
          "notebook.focusedCellBorder" = c.orange;
        };
      };

      keybindings =
        let
          commandMode = "notebookEditorFocused && !inputFocus && !notebookOutputInputFocused";
          cell = key: command: {
            inherit key command;
            when = commandMode;
          };
        in
        [
          # Esc in a cell's Normal mode reaches Neovim (vscode/nvim.lua), which
          # clears the search highlight and then leaves the cell.
          {
            key = "escape";
            command = "vscode-neovim.escape";
            when = "editorTextFocus && neovim.init && neovim.mode == normal && notebookCellFocused && !editorHoverVisible && !markersNavigationVisible && !parameterHintsVisible && !inReferenceSearchEditor && !referenceSearchVisible && !findWidgetVisible && !notificationCenterVisible";
          }
          # Completion keys as in Neovim's blink.cmp.
          {
            key = "ctrl+y";
            command = "acceptSelectedSuggestion";
            when = "suggestWidgetVisible && textInputFocus";
          }
          {
            key = "ctrl+e";
            command = "hideSuggestWidget";
            when = "suggestWidgetVisible && textInputFocus";
          }
          # Vim's verbs on whole cells once Esc has left one; j/k/gg/G are
          # vscode-neovim's list keys.
          (cell "d d" "notebook.cell.cut")
          (cell "y y" "notebook.cell.copy")
          (cell "p" "notebook.cell.paste")
          (cell "shift+p" "notebook.cell.pasteAbove")
          (cell "o" "notebook.cell.insertCodeCellBelow")
          (cell "shift+o" "notebook.cell.insertCodeCellAbove")
          (cell "u" "undo")
          (cell "ctrl+r" "redo")
          (cell "shift+j" "notebook.cell.joinBelow")
          (cell "/" "notebook.find")
          # y starts `y y`; ,y converts a cell to code from inside it.
          {
            key = "y";
            command = "-notebook.cell.changeToCode";
          }
        ]
        # mini.move's Alt-h/j/k/l on Visual selections; vscode-neovim forwards
        # no Alt keys by default.
        ++
          map
            (k: {
              key = "alt+${k}";
              command = "vscode-neovim.send";
              args = "<M-${k}>";
              when = "editorTextFocus && neovim.init && neovim.mode == visual";
            })
            [
              "h"
              "j"
              "k"
              "l"
            ];
    };
  };

  # uv writes pyproject.toml and uv.lock with 4-space arrays; tombi (here and
  # in Neovim) formats them the same way instead of fighting every `uv add`.
  xdg.configFile."tombi/config.toml".source = (pkgs.formats.toml { }).generate "tombi-config.toml" {
    overrides = [
      {
        files.include = [
          "**/pyproject.toml"
          "**/uv.lock"
        ];
        format.rules.indent-width = 4;
      }
    ];
  };
}
