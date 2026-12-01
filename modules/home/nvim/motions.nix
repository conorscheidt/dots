# Motions, text objects and operators: the editing core that Neovim and VS
# Code's Neovim share (vscode/nvim.nix builds the second from this module).
{ lib, ... }:
let
  inherit (lib.nixvim) mkRaw;
  key = lhs: rhs: desc: {
    __unkeyed-1 = lhs;
    __unkeyed-2 = mkRaw rhs;
    inherit desc;
  };
  modeKey =
    mode: lhs: rhs: desc:
    key lhs rhs desc // { inherit mode; };
  plug = mode: lhs: name: desc: {
    __unkeyed-1 = lhs;
    __unkeyed-2 = "<Plug>(${name})";
    inherit mode desc;
  };

  # Parsed first: a buffer without a highlighter (every notebook cell in VS
  # Code) has no current tree for mini.ai to read.
  treesitterObject =
    a: i:
    mkRaw ''
      function(...)
        local parser = vim.treesitter.get_parser(nil, nil, { error = false })
        if parser then parser:parse() end
        return require("mini.ai").gen_spec.treesitter({ a = ${a}, i = ${i} })(...)
      end
    '';

  # ]c/[c keep Vim's diff-hunk meaning inside diff windows.
  move = lhs: fn: query: desc: {
    mode = [
      "n"
      "x"
      "o"
    ];
    key = lhs;
    action = mkRaw ''
      function()
        if vim.wo.diff and ("${lhs}"):find("[cC]") then return vim.cmd.normal({ "${lhs}", bang = true }) end
        -- Buffers without a parser (TeX) would raise E5108.
        if not vim.treesitter.get_parser(nil, nil, { error = false }) then return end
        require("nvim-treesitter-textobjects.move").${fn}("${query}", "textobjects")
      end
    '';
    options.desc = desc;
  };
in
{
  globals = {
    mapleader = " ";
    maplocalleader = ",";
    loaded_netrw = 1;
    loaded_netrwPlugin = 1;
    loaded_nvim_dir_plugin = 1;
    loaded_gzip = 1;
    loaded_tarPlugin = 1;
    loaded_nvim_zip_plugin = 1;
    loaded_tutor_mode_plugin = 1;
    loaded_remote_plugins = 1;
  };

  opts = {
    clipboard = "unnamedplus";
    ignorecase = true;
    shiftround = true;
    showmode = false;
    smartcase = true;
    timeoutlen = 300;
    undolevels = 10000;
    virtualedit = "block";
  };

  plugins.lz-n.enable = true;

  plugins.flash = {
    enable = true;
    # Loaded after the first frame rather than on the first jump, so f/t/;/,
    # are flash's char mode all session instead of switching midway.
    lazyLoad.settings.event = "DeferredUIEnter";
    lazyLoad.settings.keys = [
      (modeKey [ "n" "x" "o" ] "s" ''function() require("flash").jump() end'' "Flash")
      (modeKey [ "n" "x" "o" ] "S" ''function() require("flash").treesitter() end'' "Flash Treesitter")
      (modeKey "o" "r" ''function() require("flash").remote() end'' "Remote Flash")
      (modeKey [
        "o"
        "x"
      ] "R" ''function() require("flash").treesitter_search() end'' "Treesitter Search")
      (modeKey "c" "<c-s>" ''function() require("flash").toggle() end'' "Toggle Flash Search")
    ];
  };

  plugins.mini-ai = {
    enable = true;
    settings = {
      n_lines = 500;
      # Visual an/in stay Neovim's (treesitter node / LSP selectionRange).
      mappings = {
        around_next = "aN";
        inside_next = "iN";
        around_last = "aL";
        inside_last = "iL";
      };
      # Tree-sitter functions and classes as mini.ai objects, so counts and
      # next/last (aNf, iLc) work for them too; tree-sitter-textobjects
      # only moves.
      custom_textobjects = {
        f = treesitterObject ''"@function.outer"'' ''"@function.inner"'';
        c = treesitterObject ''"@class.outer"'' ''"@class.inner"'';
        o = treesitterObject ''{ "@block.outer", "@conditional.outer", "@loop.outer" }'' ''{ "@block.inner", "@conditional.inner", "@loop.inner" }'';
        t = [
          "<([%p%w]-)%f[^<%w][^<>]->.-</%1>"
          "^<.->().*()</[^/]->$"
        ];
        d = [ "%f[%d]%d+" ];
        u = mkRaw ''require("mini.ai").gen_spec.function_call()'';
        U = mkRaw ''require("mini.ai").gen_spec.function_call({ name_pattern = "[%w_]" })'';
        g = mkRaw ''
          function(ai_type)
            local first, last = 1, vim.fn.line("$")
            if ai_type == "i" then
              first, last = vim.fn.nextnonblank(first), vim.fn.prevnonblank(last)
              if first == 0 or last == 0 then return { from = { line = 1, col = 1 } } end
            end
            return { from = { line = first, col = 1 }, to = { line = last, col = math.max(vim.fn.getline(last):len(), 1) } }
          end
        '';
      };
    };
    lazyLoad.settings.event = "DeferredUIEnter";
  };

  plugins.mini-surround = {
    enable = true;
    settings.mappings = {
      add = "gsa";
      delete = "gsd";
      find = "gsf";
      find_left = "gsF";
      highlight = "gsh";
      replace = "gsr";
      update_n_lines = "gsn";
    };
    lazyLoad.settings.keys = [
      {
        __unkeyed-1 = "gsa";
        mode = [
          "n"
          "x"
        ];
        desc = "Add Surrounding";
      }
      {
        __unkeyed-1 = "gsd";
        desc = "Delete Surrounding";
      }
      {
        __unkeyed-1 = "gsf";
        desc = "Find Right Surrounding";
      }
      {
        __unkeyed-1 = "gsF";
        desc = "Find Left Surrounding";
      }
      {
        __unkeyed-1 = "gsh";
        desc = "Highlight Surrounding";
      }
      {
        __unkeyed-1 = "gsr";
        desc = "Replace Surrounding";
      }
      {
        __unkeyed-1 = "gsn";
        desc = "Update MiniSurround.config.n_lines";
      }
    ];
  };

  # Alt-h/j/k/l resize splits in Normal mode (smart-splits), so mini.move
  # only moves Visual selections.
  plugins.mini-move = {
    enable = true;
    settings.mappings = {
      left = "<M-h>";
      right = "<M-l>";
      down = "<M-j>";
      up = "<M-k>";
      line_left = "";
      line_right = "";
      line_down = "";
      line_up = "";
    };
    lazyLoad.settings.keys =
      map
        (lhs: {
          __unkeyed-1 = lhs;
          mode = "x";
        })
        [
          "<M-h>"
          "<M-j>"
          "<M-k>"
          "<M-l>"
        ];
  };

  plugins.yanky = {
    enable = true;
    settings = {
      highlight = {
        on_yank = false; # the core TextYankPost autocmd already flashes yanks
        timer = 150;
      };
    };
    # Setup reads the system clipboard (pbpaste, ~40 ms in all), so it also
    # loads at the first idle moment rather than stalling the first y or p.
    lazyLoad.settings.event = "CursorHold";
    lazyLoad.settings.keys = [
      (plug [ "n" "x" ] "y" "YankyYank" "Yank Text")
      (plug [ "n" "x" ] "p" "YankyPutAfter" "Put Text After Cursor")
      (plug [ "n" "x" ] "P" "YankyPutBefore" "Put Text Before Cursor")
      (plug [ "n" "x" ] "gp" "YankyGPutAfter" "Put Text After Selection")
      (plug [ "n" "x" ] "gP" "YankyGPutBefore" "Put Text Before Selection")
      (plug "n" "[y" "YankyCycleForward" "Cycle Forward Through Yank History")
      (plug "n" "]y" "YankyCycleBackward" "Cycle Backward Through Yank History")
      (plug "n" "]p" "YankyPutIndentAfterLinewise" "Put Indented After Cursor (Linewise)")
      (plug "n" "[p" "YankyPutIndentBeforeLinewise" "Put Indented Before Cursor (Linewise)")
      (plug "n" ">p" "YankyPutIndentAfterShiftRight" "Put and Indent Right")
      (plug "n" "<p" "YankyPutIndentAfterShiftLeft" "Put and Indent Left")
      (plug "n" "=p" "YankyPutAfterFilter" "Put After Applying a Filter")
    ];
  };

  plugins.dial = {
    enable = true;
    lazyLoad.settings = {
      keys =
        let
          dial =
            mode: dir: g: lhs:
            modeKey mode lhs ''function() require("dial.map").manipulate("${dir}", "${g}${
              if mode == "n" then "normal" else "visual"
            }") end'' "${lib.toSentenceCase dir}";
        in
        [
          (dial "n" "increment" "" "<C-a>")
          (dial "n" "decrement" "" "<C-x>")
          (dial "x" "increment" "" "<C-a>")
          (dial "x" "decrement" "" "<C-x>")
          (dial "n" "increment" "g" "g<C-a>")
          (dial "n" "decrement" "g" "g<C-x>")
          (dial "x" "increment" "g" "g<C-a>")
          (dial "x" "decrement" "g" "g<C-x>")
        ];
      after = mkRaw ''
        function()
          local augend = require("dial.augend")
          require("dial.config").augends:register_group({
            default = {
              augend.integer.alias.decimal_int,
              augend.integer.alias.hex,
              augend.date.alias["%Y-%m-%d"],
              augend.constant.alias.bool,
              augend.semver.alias.semver,
              augend.constant.new({ elements = { "&&", "||" }, word = false, cyclic = true }),
              augend.constant.new({ elements = { "let", "const" } }),
              augend.constant.new({ elements = { "True", "False" } }),
            },
          })
        end
      '';
    };
  };

  # Each Neovim chooses its own grammars and highlighting.
  plugins.treesitter.enable = true;
  plugins.treesitter-textobjects.enable = true;
  autoCmd = [
    {
      event = [
        "BufReadPre"
        "BufNewFile"
      ];
      once = true;
      callback = mkRaw ''
        function()
          require("nvim-treesitter-textobjects").setup({ move = { set_jumps = true } })
        end
      '';
    }
  ];

  keymaps = [
    (move "]f" "goto_next_start" "@function.outer" "Next Function Start")
    (move "]c" "goto_next_start" "@class.outer" "Next Class Start")
    (move "]a" "goto_next_start" "@parameter.inner" "Next Parameter Start")
    (move "]F" "goto_next_end" "@function.outer" "Next Function End")
    (move "]C" "goto_next_end" "@class.outer" "Next Class End")
    (move "]A" "goto_next_end" "@parameter.inner" "Next Parameter End")
    (move "[f" "goto_previous_start" "@function.outer" "Prev Function Start")
    (move "[c" "goto_previous_start" "@class.outer" "Prev Class Start")
    (move "[a" "goto_previous_start" "@parameter.inner" "Prev Parameter Start")
    (move "[F" "goto_previous_end" "@function.outer" "Prev Function End")
    (move "[C" "goto_previous_end" "@class.outer" "Prev Class End")
    (move "[A" "goto_previous_end" "@parameter.inner" "Prev Parameter End")
  ];
}
