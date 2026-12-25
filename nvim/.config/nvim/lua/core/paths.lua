local M = {}

-- Default command names.
M.defaults = {
  -- lsp tools
  ty = "ty",
  clangd = "clangd",
  neocmake = "neocmakelsp",
  basedpyright = "basedpyright-langserver",
  -- linter tools
  ruff = "ruff",

  -- dap tools
  codelldb = "codelldb",

  -- format tools
  gersemi = "gersemi",
  ["clang-format"] = "clang-format",

  -- utils
  ctags = "ctags-universal",
  delta = "delta",
}

-- Machine-local paths can override or add command names.
local has_local_paths, local_paths = pcall(require, "local_paths")
M.paths = vim.tbl_extend(
  "force",
  M.defaults,
  has_local_paths and type(local_paths) == "table" and local_paths or {}
)
_G.Paths = M.paths

return M
