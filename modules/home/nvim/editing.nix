# Editing, navigation, treesitter, git signs, sessions and pane movement.
# The motions VS Code's Neovim shares are in motions.nix.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.lib.nixvim) mkRaw;
  key = lhs: rhs: desc: {
    __unkeyed-1 = lhs;
    __unkeyed-2 = mkRaw rhs;
    inherit desc;
  };
  modeKey =
    mode: lhs: rhs: desc:
    key lhs rhs desc // { inherit mode; };
  splitKey = lhs: method: key lhs ''function() require("smart-splits").${method}() end'';

  # smart-splits v3 keeps multiplexer support in separate backend plugins.
  smart-splits-tmux = pkgs.vimUtils.buildVimPlugin {
    pname = "smart-splits-backend-tmux";
    version = "0-unstable-2026-09-22";
    src = pkgs.fetchFromGitHub {
      owner = "smart-splits-nvim";
      repo = "backend-tmux";
      rev = "9e9e6aa9b3eb7a8d3896a993611622ac97abff52";
      hash = "sha256-RcJdM6wFHZOEOK+cXVIT10anktqGgIilPmojFpdY+4g=";
    };
  };

in
{
  programs.nixvim = {
    imports = [ ./motions.nix ];

    # mini.nvim modules as separate plugins, each loaded when it is needed;
    # icons stay eager because snacks and which-key ask for them.
    plugins.mini-icons = {
      enable = true;
      mockDevIcons = true;
    };
    # Insert-mode autopairs that reuse an unmatched closer (`foo|)` + `(`
    # gives `foo(|)`), from an indent-aware parser that also marks unmatched
    # delimiters. Loaded right after the first frame (its highlighter attaches
    # at the next redraw), so those marks are there in Normal mode before any
    # typing. Its parser lacks HTML, CSS, YAML and Astro, so the builtin
    # matchparen stays. The cmdline is left alone: 0.7.1 judges it by the
    # current buffer's parse state.
    plugins.blink-pairs = {
      enable = true;
      settings = {
        mappings = {
          cmdline = false;
          pairs =
            let
              # Close a pair only where nothing but whitespace, a closer or a
              # separator follows; before text you are wrapping it, so
              # `|Reverse<u64>` + `(` stays `(Reverse<u64>`. No padding: a space
              # typed inside `{|}` is yours, so `{ a }` types as `{ a }`.
              free = ''
                function(ctx)
                  local next = ctx:text_after_cursor(1)
                  return next == "" or next:match("[%s%)%]%}>,;]") ~= nil
                end
              '';
              bracket = open: close: {
                __unkeyed-1 = open;
                __unkeyed-2 = close;
                open = mkRaw free;
                space = false;
              };
            in
            {
              "(" = [ (bracket "(" ")") ];
              "[" = [ (bracket "[" "]") ];
              "{" = [ (bracket "{" "}") ];
              # Enter between `>` and `</` (ts-autotag's `<div>|</div>`) opens an
              # indented block; the rule never inserts or skips anything.
              ">" = [
                {
                  __unkeyed-1 = ">";
                  __unkeyed-2 = "</";
                  open = false;
                  close = false;
                  open_or_close = false;
                  space = false;
                  backspace = false;
                  languages = [
                    "html"
                    "xml"
                    "tsx"
                    "javascript"
                    "astro"
                  ];
                }
              ];
              # Upstream's generics rule, minus tsx: ts-autotag's `>` closes JSX
              # tags there and would shadow the closer (`Array<T>|>`).
              "<" = [
                {
                  __unkeyed-1 = "<";
                  __unkeyed-2 = ">";
                  open = mkRaw ''function(ctx) return ctx.ts:whitelist("angle").matches and (${free})(ctx) end'';
                  space = false;
                  languages = [
                    "rust"
                    "typescript"
                    "java"
                    "c_sharp"
                    "kotlin"
                    "swift"
                    "dart"
                    "haxe"
                  ];
                }
              ];
            };
        };
        highlights = {
          # A single attribute-less group: no rainbow, unmatched still marked.
          groups = [ "BlinkPairs" ];
          # nvt (cp/timed.lua) is assist-free, so it gets no unmatched hints.
          unmatched_group = mkRaw ''vim.env.NVIM_CP == "timed" and "" or "DiagnosticError"'';
          matchparen.enabled = false;
        };
      };
      lazyLoad.settings.event = [
        "DeferredUIEnter"
        "InsertEnter"
      ];
    };
    plugins.mini-hipatterns = {
      enable = true;
      settings.highlighters.hex_color = mkRaw ''require("mini.hipatterns").gen_highlighter.hex_color()'';
      # Enables itself in every open window on setup.
      lazyLoad.settings.event = "DeferredUIEnter";
    };
    # Indentation detected from the file (Biome projects indent with tabs).
    # It runs after FileType, so options.nix's 2 spaces and the C family's 4
    # apply only to new or unindented files; an .editorconfig still wins.
    plugins.guess-indent = {
      enable = true;
      lazyLoad.settings.event = [
        "BufReadPre"
        "BufNewFile"
      ];
    };

    plugins.yanky.lazyLoad.settings.keys = [
      (modeKey [ "n" "x" ] "<leader>sy" "function() Snacks.picker.yanky() end" "Yank History")
    ];

    plugins.inc-rename = {
      enable = true;
      # Loaded on attach: lz.n's stub command for `cmd` has no live preview.
      lazyLoad.settings.event = "LspAttach";
    };

    plugins.harpoon = {
      enable = true;
      settings.settings.save_on_toggle = true;
      lazyLoad.settings.keys = [
        (key "<leader>H" ''function() require("harpoon"):list():add() end'' "Harpoon File")
        (key "<leader>h"
          ''function() local h = require("harpoon"); h.ui:toggle_quick_menu(h:list(), { border = vim.o.winborder }) end''
          "Harpoon Quick Menu"
        )
      ]
      ++ map (
        i:
        key "<leader>${toString i}" ''function() require("harpoon"):list():select(${toString i}) end''
          "Harpoon to File ${toString i}"
      ) (lib.range 1 9);
    };

    plugins.treesitter = {
      enable = true;
      highlight.enable = true;
      # Indentation is chosen below, per filetype.
      indent.enable = false;
      folding.enable = true;
      grammarPackages =
        map (name: config.programs.nixvim.plugins.treesitter.package.builtGrammars.${name})
          [
            "astro"
            "bash"
            "c"
            "cpp"
            "css"
            "diff"
            "fish"
            "git_rebase"
            "gitcommit"
            "gitignore"
            "html"
            "javascript"
            "jsdoc"
            "json"
            "lua"
            "luadoc"
            "luap"
            "make"
            "markdown"
            "markdown_inline"
            "nix"
            "printf"
            "python"
            "query"
            "regex"
            "rust"
            "toml"
            "tsx"
            "typescript"
            "vim"
            "vimdoc"
            "xml"
            "yaml"
          ];
    };
    autoGroups.resume_project = { };
    autoCmd = [
      # Plain `nvim` in a project resumes it: the last session, or the file
      # picker for a project not edited before. sesh starts every new project
      # this way (terminal.nix).
      {
        event = "StdinReadPre";
        group = "resume_project";
        callback = mkRaw "function() vim.g.started_with_stdin = true end";
      }
      {
        event = "VimEnter";
        group = "resume_project";
        nested = true;
        callback = mkRaw ''
          function()
            local plain = vim.fn.argc(-1) == 0 and not vim.g.started_with_stdin and #vim.api.nvim_list_uis() > 0
            if not plain or require("core").cp_session() or vim.uv.cwd() == vim.uv.os_homedir() then
              return
            end
            require("lz.n").trigger_load("persistence.nvim")
            require("persistence").load()
            if vim.api.nvim_buf_get_name(0) == "" and vim.bo.buftype == "" and not vim.bo.modified then
              Snacks.picker.files({ cwd = require("core").root() })
            end
          end
        '';
      }
      {
        event = "FileType";
        group = "core";
        # Runtime indent scripts keep working on half-typed code, where
        # tree-sitter's indentexpr misplaces blocks (a statement left
        # unfinished below a new `if {` put it, its body and `}` at column 0).
        # So tree-sitter indents only filetypes without a script (Nix, TOML,
        # ...); TSX/JSX mix both (after/indent, core.jsx_indent).
        desc = "Tree-sitter indentation where no indent script exists";
        callback = mkRaw ''
          function(ev)
            local ft = vim.bo[ev.buf].filetype
            local lang = vim.treesitter.language.get_lang(ft)
            if lang and #vim.treesitter.query.get_files(lang, "indents") > 0
              and #vim.api.nvim_get_runtime_file("indent/" .. ft .. ".*", false) == 0 then
              vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
            end
          end
        '';
      }
    ];
    plugins.treesitter-context = {
      enable = true;
      settings = {
        max_lines = 3;
        multiline_threshold = 1;
      };
      # Updates the current window when it is enabled.
      lazyLoad.settings.event = "DeferredUIEnter";
    };
    plugins.ts-autotag = {
      enable = true;
      # Rust (no rstml grammar here) and plain TypeScript have no tags to
      # close, and the buffer-local `>` would shadow blink.pairs' closer,
      # typing `Vec<u8>` as `Vec<u8>|>`.
      settings.per_filetype = {
        rust.enable_close = false;
        typescript.enable_close = false;
      };
      lazyLoad.settings.event =
        let
          markup = "*.html,*.htm,*.xml,*.svg,*.jsx,*.tsx,*.astro,*.php";
        in
        [
          "BufReadPre ${markup}"
          "BufNewFile ${markup}"
        ];
    };
    plugins.ts-comments = {
      enable = true;
      lazyLoad.settings.event = "DeferredUIEnter";
    };

    plugins.todo-comments = {
      enable = true;
      lazyLoad.settings = {
        # Highlights every open window on setup.
        event = "DeferredUIEnter";
        keys = [
          (key "]t" ''function() require("todo-comments").jump_next() end'' "Next Todo Comment")
          (key "[t" ''function() require("todo-comments").jump_prev() end'' "Prev Todo Comment")
          (key "<leader>st" "function() Snacks.picker.todo_comments() end" "Todo")
          (key "<leader>sT"
            ''function() Snacks.picker.todo_comments({ keywords = { "TODO", "FIX", "FIXME" } }) end''
            "Todo/Fix/Fixme"
          )
        ];
      };
    };

    plugins.grug-far = {
      enable = true;
      settings.headerMaxWidth = 80;
      lazyLoad.settings = {
        cmd = [
          "GrugFar"
          "GrugFarWithin"
        ];
        keys = [
          (modeKey [ "n" "x" ] "<leader>sr" ''
            function()
              local ext = vim.bo.buftype == "" and vim.fn.expand("%:e")
              require("grug-far").open({ transient = true, prefills = { filesFilter = ext and ext ~= "" and "*." .. ext or nil } })
            end
          '' "Search and Replace")
        ];
      };
    };

    plugins.persistence = {
      enable = true;
      # Every save (quit) and restore asks git for the branch; as a string
      # that went through 'shell' (fish), ~20 ms instead of ~6 ms.
      package = pkgs.vimPlugins.persistence-nvim.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./patches/persistence-branch-no-shell.patch ];
      });
      lazyLoad.settings = {
        event = "BufReadPre";
        keys = [
          (key "<leader>qs" ''function() require("persistence").load() end'' "Restore Session")
          (key "<leader>qS" ''function() require("persistence").select() end'' "Select Session")
          (key "<leader>ql" ''function() require("persistence").load({ last = true }) end''
            "Restore Last Session"
          )
          (key "<leader>qd" ''function() require("persistence").stop() end'' "Don't Save Current Session")
        ];
      };
    };

    # C-h/j/k/l cross Neovim splits, then tmux panes (the backend sets the
    # pane's @pane-is-vim, which tmux's root bindings test). Its setup runs
    # tmux synchronously (~15 ms), so it waits for the first frame; a key
    # pressed before that still reaches tmux.
    plugins.smart-splits = {
      enable = true;
      settings = {
        mux.backend = "smart-splits-backend-tmux";
        move.at_edge = "stop";
      };
      lazyLoad.settings = {
        event = "DeferredUIEnter";
        keys = [
          (splitKey "<C-h>" "move_cursor_left" "Go to Left Window")
          (splitKey "<C-j>" "move_cursor_down" "Go to Lower Window")
          (splitKey "<C-k>" "move_cursor_up" "Go to Upper Window")
          (splitKey "<C-l>" "move_cursor_right" "Go to Right Window")
          (splitKey "<A-h>" "resize_left" "Resize Left")
          (splitKey "<A-j>" "resize_down" "Resize Down")
          (splitKey "<A-k>" "resize_up" "Resize Up")
          (splitKey "<A-l>" "resize_right" "Resize Right")
        ];
      };
    };

    plugins.gitsigns = {
      enable = true;
      # After the first frame; setup attaches to every buffer already open.
      lazyLoad.settings.event = "DeferredUIEnter";
      settings = {
        signs = {
          add.text = "▎";
          change.text = "▎";
          delete.text = "";
          topdelete.text = "";
          changedelete.text = "▎";
          untracked.text = "▎";
        };
        signs_staged = {
          add.text = "▎";
          change.text = "▎";
          delete.text = "";
          topdelete.text = "";
          changedelete.text = "▎";
        };
        on_attach = mkRaw ''
          function(buf)
            local gs = package.loaded.gitsigns
            local function map(mode, l, r, desc) vim.keymap.set(mode, l, r, { buffer = buf, desc = desc, silent = true }) end
            map("n", "]h", function() if vim.wo.diff then vim.cmd.normal({ "]c", bang = true }) else gs.nav_hunk("next") end end, "Next Hunk")
            map("n", "[h", function() if vim.wo.diff then vim.cmd.normal({ "[c", bang = true }) else gs.nav_hunk("prev") end end, "Prev Hunk")
            map("n", "]H", function() gs.nav_hunk("last") end, "Last Hunk")
            map("n", "[H", function() gs.nav_hunk("first") end, "First Hunk")
            map({ "n", "x" }, "<leader>ghs", ":Gitsigns stage_hunk<CR>", "Stage Hunk")
            map({ "n", "x" }, "<leader>ghr", ":Gitsigns reset_hunk<CR>", "Reset Hunk")
            map("n", "<leader>ghS", gs.stage_buffer, "Stage Buffer")
            map("n", "<leader>ghR", gs.reset_buffer, "Reset Buffer")
            map("n", "<leader>ghp", gs.preview_hunk_inline, "Preview Hunk Inline")
            map("n", "<leader>ghb", function() gs.blame_line({ full = true }) end, "Blame Line")
            map("n", "<leader>ghB", function() gs.blame() end, "Blame Buffer")
            map("n", "<leader>ghd", gs.diffthis, "Diff This")
            map("n", "<leader>ghD", function() gs.diffthis("~") end, "Diff This ~")
            map({ "o", "x" }, "ih", ":<C-U>Gitsigns select_hunk<CR>", "GitSigns Select Hunk")
          end
        '';
      };
    };

    plugins.render-markdown = {
      enable = true;
      settings = {
        code = {
          sign = false;
          width = "block";
          right_pad = 1;
        };
        heading = {
          sign = false;
          # A list would merge into the default icons; a function replaces them.
          icons = mkRaw "function() return '' end";
        };
        checkbox.enabled = false;
        # Hovers and other plugin previews: no language row above code blocks
        # (it made hovers a third taller), and no raw text under the cursor.
        overrides.buftype.nofile = {
          anti_conceal.enabled = false;
          code.language = false;
        };
      };
      # Loading runs its plugin/ script, which sets up with the defaults and
      # renders the buffer that triggered the load (often a hover) before this
      # setup; redraw it with the configuration above.
      luaConfig.post = ''require("render-markdown").enable()'';
      lazyLoad.settings.ft = "markdown";
    };

    extraPlugins = [ smart-splits-tmux ];
    # Sourced after the bundled indent scripts for these filetypes.
    extraFiles = {
      "after/indent/typescriptreact.lua".text = ''
        vim.bo.indentexpr = "v:lua.require'core'.jsx_indent('GetTypescriptIndent')"
      '';
      "after/indent/javascriptreact.lua".text = ''
        vim.bo.indentexpr = "v:lua.require'core'.jsx_indent('GetJavascriptIndent')"
      '';
    };

    keymaps = [
      {
        mode = "n";
        key = "<leader>um";
        action = mkRaw ''function() require("lz.n").trigger_load("render-markdown.nvim"); require("render-markdown").toggle() end'';
        options.desc = "Toggle Markdown Rendering";
      }
    ];
  };
}
