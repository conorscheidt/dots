-- Keys that reach into VS Code. Notebook cells are separate Neovim buffers
-- named by their vscode-notebook-cell: URI.
local vscode = require("vscode")

local function map(mode, lhs, rhs, desc, opts)
  vim.keymap.set(mode, lhs, rhs, vim.tbl_extend("force", { desc = desc }, opts or {}))
end
local function act(cmd)
  return function() vscode.action(cmd) end
end
local function in_cell() return vim.startswith(vim.b.vscode_uri or "", "vscode-notebook-cell:") end

-- keybindings.json forwards Esc in a cell's Normal mode: clear the search
-- highlight as Neovim's Esc does, then leave the cell as Jupyter's does.
map("n", "<Esc>", function()
  vim.cmd.nohlsearch()
  if in_cell() then vscode.action("notebook.cell.quitEdit") end
end, "Clear hlsearch / Leave Cell")

-- j/k past a cell's last or first line continue into the next or previous
-- cell, as VS Code's arrows do. Counted motions and operators stop at the edge.
map("n", "j", function()
  if vim.v.count == 0 and in_cell() and vim.fn.line(".") == vim.fn.line("$") then
    return "<Cmd>lua require('vscode').action('notebook.focusNextEditor')<CR>"
  end
  return "j"
end, "Down / Next Cell", { expr = true })
map("n", "k", function()
  if vim.v.count == 0 and in_cell() and vim.fn.line(".") == 1 then
    return "<Cmd>lua require('vscode').action('notebook.focusPreviousEditor')<CR>"
  end
  return "k"
end, "Up / Previous Cell", { expr = true })

-- Ctrl-h/j/k/l as smart-splits: cells are the panes inside a notebook.
map("n", "<C-j>", function()
  vscode.action(in_cell() and "notebook.focusNextEditor" or "workbench.action.navigateDown")
end, "Next Cell")
map("n", "<C-k>", function()
  vscode.action(in_cell() and "notebook.focusPreviousEditor" or "workbench.action.navigateUp")
end, "Previous Cell")
map("n", "<C-h>", act("workbench.action.navigateLeft"), "Go to Left Group")
map("n", "<C-l>", act("workbench.action.navigateRight"), "Go to Right Group")

-- Neovim's LSP keys; gd and K are the extension's own.
map("n", "gr", act("editor.action.goToReferences"), "References", { nowait = true })
map("n", "gI", act("editor.action.goToImplementation"), "Goto Implementation")
map("n", "gy", act("editor.action.goToTypeDefinition"), "Goto T[y]pe Definition")
map("n", "gD", act("editor.action.revealDeclaration"), "Goto Declaration")
map("n", "gK", act("editor.action.triggerParameterHints"), "Signature Help")
map("n", "gai", act("editor.showIncomingCalls"), "C[a]lls Incoming")
map("n", "gao", act("editor.showOutgoingCalls"), "C[a]lls Outgoing")
map({ "n", "x" }, "<leader>ca", act("editor.action.quickFix"), "Code Action")
map("n", "<leader>cA", act("editor.action.sourceAction"), "Source Action")
map("n", "<leader>co", act("editor.action.organizeImports"), "Organize Imports")
map("n", "<leader>cr", act("editor.action.rename"), "Rename")
map("n", "<leader>cd", act("editor.action.showHover"), "Line Diagnostics")
map("n", "]]", act("editor.action.wordHighlight.next"), "Next Reference")
map("n", "[[", act("editor.action.wordHighlight.prev"), "Prev Reference")
map("n", "]d", act("editor.action.marker.next"), "Next Diagnostic")
map("n", "[d", act("editor.action.marker.prev"), "Prev Diagnostic")
map("n", "<leader>ss", act("workbench.action.gotoSymbol"), "Symbols")
map("n", "<leader>sS", act("workbench.action.showAllSymbols"), "Workspace Symbols")

-- Neovim's pickers, as VS Code's.
map("n", "<leader><space>", act("workbench.action.quickOpen"), "Find Files")
map("n", "<leader>/", act("workbench.action.findInFiles"), "Grep")
map("n", "<leader>sw", function()
  vscode.action("workbench.action.findInFiles", { args = { query = vim.fn.expand("<cword>") } })
end, "Grep Word")
map("x", "<leader>sw", act("workbench.action.findInFiles"), "Grep Selection")
map("n", "<leader>,", act("workbench.action.showAllEditors"), "Buffers")
map("n", "<leader>fr", act("workbench.action.openRecent"), "Recent")
map("n", "<leader>sb", act("notebook.find"), "Find in Notebook")
map("n", "<leader>sd", act("workbench.actions.view.problems"), "Diagnostics")
map("n", "<leader>sC", act("workbench.action.showCommands"), "Commands")
map("n", "<leader>sk", act("workbench.action.openGlobalKeybindings"), "Keymaps")
map("n", "<leader>e", act("workbench.view.explorer"), "Explorer")
map("n", "<S-h>", act("workbench.action.previousEditor"), "Prev Buffer")
map("n", "<S-l>", act("workbench.action.nextEditor"), "Next Buffer")
map("n", "<leader>bd", act("workbench.action.closeActiveEditor"), "Delete Buffer")
map("n", "<leader>bo", act("workbench.action.closeOtherEditors"), "Delete Other Buffers")
map("n", "<leader>ul", act("notebook.toggleLineNumbers"), "Toggle Line Numbers")
map("n", "<leader>uz", act("workbench.action.toggleZenMode"), "Toggle Zen Mode")
map("n", "<leader>-", "<C-W>s", "Split Window Below", { remap = true })
map("n", "<leader>|", "<C-W>v", "Split Window Right", { remap = true })
map("n", "<leader>wd", "<C-W>c", "Delete Window", { remap = true })

-- Notebook and kernel under localleader, Neovim's filetype keys. VS Code's
-- Ctrl/Shift/Alt-Enter still run cells in every mode.
for lhs, spec in pairs({
  r = { "notebook.cell.execute", "Run Cell" },
  R = { "notebook.execute", "Run All" },
  a = { "notebook.cell.executeCellsAbove", "Run Above" },
  b = { "notebook.cell.executeCellAndBelow", "Run Cell and Below" },
  i = { "notebook.interruptExecution", "Interrupt Kernel" },
  k = { "jupyter.restartkernel", "Restart Kernel" },
  c = { "notebook.cell.clearOutputs", "Clear Output" },
  C = { "notebook.clearAllCellsOutputs", "Clear All Outputs" },
  o = { "notebook.cell.toggleOutputs", "Toggle Output" },
  s = { "notebook.cell.split", "Split Cell at Cursor" },
  j = { "notebook.cell.joinBelow", "Join Cell Below" },
  m = { "notebook.cell.changeToMarkdown", "Cell to Markdown" },
  y = { "notebook.cell.changeToCode", "Cell to Code" },
  v = { "jupyter.openVariableView", "Variables" },
}) do
  map("n", "<localleader>" .. lhs, act(spec[1]), spec[2])
end
