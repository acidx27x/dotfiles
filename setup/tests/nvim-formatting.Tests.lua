-- Run from the repository root: nvim --clean -l setup/tests/nvim-formatting.Tests.lua
vim.opt.runtimepath:prepend("nvim/.config/nvim")
vim.g.mapleader = " "
require("core.paths")

local options
local format_calls = {}
package.preload.conform = function()
  return {
    setup = function(config)
      options = config
    end,
    format = function(_, callback)
      table.insert(format_calls, vim.fn.mode())
      if callback then
        callback(nil, true)
      end
    end,
  }
end
require("plugins.conform-nvim-config").setup()

local project = vim.fn.tempname()
vim.fn.mkdir(project, "p")
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_name(buf, project .. "/fixture.cpp")
vim.bo[buf].filetype = "cpp"

local ok, err = pcall(function()
  local function configure(json)
    vim.fn.writefile({ json }, project .. "/.nvim.json")
    return options.formatters_by_ft.cpp(buf)
  end

  local parsed = configure([[{"formatting":{"format_on_save":false,"filetypes":{"cpp":{
    "format_on_save":true,"formatters":["clang-format","trim_whitespace"],
    "lsp_format":"never","lsp_client":"clangd"
  }}}}]])
  assert(#parsed == 2 and parsed[1] == "clang-format" and parsed[2] == "trim_whitespace")
  assert(parsed.lsp_format == "never" and parsed.filter({ name = "clangd" }))
  assert(options.format_on_save(buf))

  local empty = configure([[{"formatting":{"filetypes":{"cpp":{"formatters":[]}}}}]])
  assert(#empty == 0)

  for _, invalid in ipairs({
    [["clang-format"]],
    [[{}]],
    [[{"one":"clang-format"}]],
    [=[["clang-format",7]]=],
    [[null]],
  }) do
    local parsed =
      configure('{"formatting":{"filetypes":{"cpp":{"formatters":' .. invalid .. "}}}}")
    assert(#parsed == 1 and parsed[1] == "clang-format", "default lost for " .. invalid)
    assert(parsed.lsp_format == "prefer")
  end

  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "inside", "inside", "outside" })
  local function feed(keys)
    vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
  end
  for _, case in ipairs({
    { "", "n", { 1, 0 } },
    { "vl", "v", { 1, 1 } },
    { "Vj", "V", { 2, 0 } },
  }) do
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    feed(case[1] .. "<Space>cf")
    assert(format_calls[#format_calls] == case[2], "formatter did not receive " .. case[2])
    assert(vim.fn.mode() == case[2] and vim.deep_equal(vim.api.nvim_win_get_cursor(0), case[3]))
    if case[2] ~= "n" then
      assert(vim.fn.getpos("v")[2] == 1 and vim.fn.getpos("v")[3] == 1)
      feed("<Esc>")
    end
  end

  local warning
  local notify = vim.notify
  vim.notify = function(message, level)
    if level == vim.log.levels.WARN then
      warning = message
    end
  end
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  feed("<C-v>j<Space>cf")
  vim.notify = notify
  assert(#format_calls == 3, "blockwise selection called the formatter")
  assert(warning and warning:find("characterwise or linewise", 1, true))
  assert(vim.fn.mode() == "\22", "blockwise selection was cleared")
  feed("<Esc>")
end)
vim.fn.delete(project, "rf")
assert(ok, err)
print("Neovim project formatter overrides and mappings passed")
