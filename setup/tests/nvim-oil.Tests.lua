-- Stage oil.nvim and oil-git.nvim at their locked revisions under stdpath("data") .. "/site".
-- Run from the repository root: nvim --clean -l setup/tests/nvim-oil.Tests.lua
vim.opt.runtimepath:prepend("nvim/.config/nvim")
vim.opt.packpath:prepend(vim.fn.stdpath("data") .. "/site")
vim.cmd.packadd("oil.nvim")
vim.cmd.packadd("oil-git.nvim")
require("plugins.oil-nvim-config")

local project = vim.fn.tempname()
local directory = vim.fs.joinpath(project, "100% ready %#Error#")
vim.fn.mkdir(directory, "p")
local ok, err = pcall(function()
  local oil = require("oil")
  local opened
  oil.open(directory, {}, function()
    opened = true
  end)
  assert(
    vim.wait(1000, function()
      return opened
    end),
    "Oil did not open the fixture"
  )
  vim.wo.number = true
  local winid = vim.api.nvim_get_current_win()
  local label = "cwd: " .. vim.fn.fnamemodify(assert(oil.get_current_dir()), ":~")
  assert(label:find("100% ready %#Error#", 1, true), "Oil opened the wrong directory")

  for _, signcolumn in ipairs({ "yes", "yes:2", "auto", "auto:1-3", "no", "number" }) do
    vim.wo.signcolumn = signcolumn
    local offset = vim.fn.getwininfo(winid)[1].textoff
    local winbar = vim.api.nvim_eval_statusline(vim.wo.winbar, {
      winid = winid,
      use_winbar = true,
      maxwidth = 512,
    })
    assert(winbar.str == string.rep(" ", offset) .. label, signcolumn .. " rendered " .. winbar.str)
  end
end)
vim.fn.delete(project, "rf")
assert(ok, err)
print("Oil winbar uses the text offset and renders literal paths")
