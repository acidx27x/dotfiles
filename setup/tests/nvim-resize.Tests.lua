-- Run from the repository root: nvim --clean -l setup/tests/nvim-resize.Tests.lua
vim.opt.runtimepath:prepend("nvim/.config/nvim")
vim.o.columns = 80
vim.o.equalalways = false
require("core.autocmds")

local api = vim.api
local function width_gap(tab)
  local left, right = unpack(api.nvim_tabpage_list_wins(tab))
  return math.abs(api.nvim_win_get_width(left) - api.nvim_win_get_width(right))
end

for i = 1, 3 do
  if i > 1 then
    vim.cmd.tabnew()
  end
  vim.cmd.vsplit()
  vim.cmd("vertical resize 15")
  assert(width_gap(api.nvim_get_current_tabpage()) > 1, "fixture splits started equal")
end

local tabs = api.nvim_list_tabpages()
api.nvim_set_current_tabpage(tabs[1])
local original_win = api.nvim_get_current_win()
api.nvim_exec_autocmds("VimResized", {})

for _, tab in ipairs(tabs) do
  assert(width_gap(tab) <= 1, "resize left a tab's splits unequal")
end
assert(api.nvim_get_current_tabpage() == tabs[1], "resize changed the active tab")
assert(api.nvim_get_current_win() == original_win, "resize changed the active split")
print("Neovim resize preserved focus and equalized splits")
