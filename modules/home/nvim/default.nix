{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  # nixpkgs wraps Neovim in a bash script: Nix's bash and one dedupe block per
  # PATH entry add ~16 ms to every launch. The same wrapper compiled by
  # makeBinaryWrapper adds ~2 ms. Its --add-flags splits on whitespace, so the
  # packpath `--cmd "set ..."` flags become --add-flag pairs.
  wrapped = config.programs.nixvim.build.nvimPackage;
  args = wrapped.generatedWrapperArgs;
  # `--add-flags '--cmd "X"'` -> `--add-flag --cmd --add-flag X`; null for
  # anything else after --add-flags.
  binaryArgs = lib.imap0 (
    i: arg:
    if arg == "--add-flags" then
      [
        "--add-flag"
        "--cmd"
        "--add-flag"
      ]
    else if i > 0 && lib.elemAt args (i - 1) == "--add-flags" then
      builtins.match ''--cmd "([^"]*)"'' arg
    else
      [ arg ]
  ) args;
  binaryWrappable =
    lib.elem pkgs.makeWrapper wrapped.nativeBuildInputs
    && !lib.elem null binaryArgs
    && !lib.hasInfix "--add-flags" wrapped.wrapperArgs;
  binaryWrapped = wrapped.overrideAttrs (old: {
    nativeBuildInputs = map (
      p: if p == pkgs.makeWrapper then pkgs.makeBinaryWrapper else p
    ) old.nativeBuildInputs;
    generatedWrapperArgs = lib.concatLists binaryArgs;
    # The flags and the multi-line VIMINIT survive the C string escaping.
    postBuild = old.postBuild + ''
      $out/bin/nvim --headless -u NONE -i NONE -n \
        +'lua if not (vim.o.packpath:find("-vim-pack-dir", 1, true) and (vim.env.VIMINIT or ""):find("dofile(", 1, true)) then vim.cmd.cquit() end' +qa
    '';
  });

  # Neovim puts its own git first on its PATH (gitsigns, :terminal, lazygit
  # inside it). 2.56.1 fixes six CVEs and is still in nixpkgs' staging.
  git =
    lib.warnIf (lib.versionAtLeast pkgs.git.version "2.56.1")
      "git: nixpkgs has ${pkgs.git.version}; drop the pin in nvim/default.nix"
      (
        pkgs.git.overrideAttrs {
          version = "2.56.1";
          # nixpkgs builds src from `version`, not finalAttrs.
          src = pkgs.fetchurl {
            url = "https://www.kernel.org/pub/software/scm/git/git-2.56.1.tar.xz";
            hash = "sha256-8LC/iSZLm9LhxkA2PnUpZDmJ2nYoFgBHPFB0XNNKYH8=";
          };
        }
      );
in
{
  imports = [
    inputs.nixvim.homeModules.nixvim
    ./options.nix
    ./ui.nix
    ./editing.nix
    ./completion.nix
    ./lsp.nix
    ./dependencies.nix
    ./format.nix
    ./debug.nix
    ./ai.nix
    ./cp.nix
    ./latex.nix
  ];

  # nixvim's package keeps the bash wrapper; this copy of it shadows its
  # nvim, vi and vim.
  home.packages = lib.optional binaryWrappable (lib.hiPrio binaryWrapped);
  warnings =
    lib.optional (!binaryWrappable)
      "nvim: nixpkgs' Neovim wrapper changed; update or drop the makeBinaryWrapper override in nvim/default.nix";

  programs.nixvim = {
    enable = true;
    # Neovim's master branch, built against this flake's nixpkgs.
    package = inputs.neovim-nightly-overlay.packages.${pkgs.stdenv.hostPlatform.system}.default;
    nixpkgs.useGlobalPackages = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    wrapRc = true;
    impureRtp = false;
    withNodeJs = false;
    withPerl = false;
    withPython3 = false;
    withRuby = false;
    dependencies.git.package = git;
    # Skip 0.12's blocking terminal-background query (~10 ms per launch);
    # 'background' stays dark, which Ghostty always is.
    env.NVIM_NOTTYFAST = "1";
    # Byte compilation already covers what vim.loader would cache (it measured
    # 2-4 ms slower on top), so it stays off and leaves no growing luac cache.
    performance = {
      byteCompileLua = {
        enable = true;
        plugins = true;
        nvimRuntime = true;
        luaLib = true;
      };
      combinePlugins = {
        enable = true;
        standalonePlugins = [
          "friendly-snippets"
          "snacks.nvim"
          "conform.nvim"
          "nvim-dap"
          "neotest"
          "inc-rename.nvim"
        ];
      };
    };
    plugins.lz-n.enable = true;
    extraFiles."lua/core.lua".source = ./lua/core.lua;
  };
}
