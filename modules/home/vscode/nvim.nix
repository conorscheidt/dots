# The Neovim inside VS Code (vscode-neovim): Neovim's shared motions
# (nvim/motions.nix) and keys that drive VS Code and its notebooks. VS Code
# draws everything, so there is no UI, LSP or completion here.
{ config, lib, ... }:
let
  c = import ../../theme.nix;
in
{
  # Its own shada and yank ring; cell buffers stay out of Neovim's oldfiles.
  env.NVIM_APPNAME = "nvim-vscode";
  impureRtp = false;
  withNodeJs = false;
  withPerl = false;
  withPython3 = false;
  withRuby = false;
  performance = {
    byteCompileLua = {
      enable = true;
      plugins = true;
    };
    combinePlugins.enable = true;
  };

  # Python cells only; VS Code does the highlighting.
  plugins.treesitter.grammarPackages = [ config.plugins.treesitter.package.builtGrammars.python ];

  # VS Code's clipboard instead of OSC 52, which has no terminal to go to.
  globals.clipboard = lib.nixvim.mkRaw "vim.g.vscode_clipboard";

  # flash's fixed colours under VS Code give way to the groups it links to in
  # Neovim (Comment, Search, IncSearch, Substitute).
  highlight = {
    FlashBackdrop.fg = c.grey1;
    FlashMatch = {
      fg = c.bg0;
      bg = c.green;
    };
    FlashCurrent = {
      fg = c.bg0;
      bg = c.red;
    };
    FlashLabel = {
      fg = c.bg0;
      bg = c.yellow;
      bold = true;
    };
  };

  # vim.ui.select is a VS Code quick pick here.
  plugins.yanky.lazyLoad.settings.keys = [
    {
      __unkeyed-1 = "<leader>sy";
      __unkeyed-2 = "<Cmd>YankyRingHistory<CR>";
      mode = [
        "n"
        "x"
      ];
      desc = "Yank History";
    }
  ];

  extraConfigLua = builtins.readFile ./nvim.lua;
}
