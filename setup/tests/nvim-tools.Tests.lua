-- Run from the repository root: nvim --clean -l setup/tests/nvim-tools.Tests.lua
vim.opt.runtimepath:prepend("nvim/.config/nvim")

local override = "/fixture bin/local clangd"
package.preload.local_paths = function()
  return { clangd = override }
end
local available = {
  [override] = true,
  clangd = true,
  ["clangd-fallback"] = true,
  neocmakelsp = true,
}
vim.fn.executable = function(command)
  return available[command] and 1 or 0
end

local paths = require("core.paths")
local tools = require("core.tools")
assert(_G.Paths == paths.paths and _G.Paths.clangd == override)
assert(tools.find_executable("clangd", { "clangd-fallback" }) == override)
available[override] = nil
assert(
  tools.find_executable("clangd", { "clangd-fallback" }) == "clangd",
  "the PATH default should precede an explicit fallback"
)
available.clangd = nil
assert(tools.find_executable("clangd", { "clangd-fallback" }) == "clangd-fallback")
assert(tools.find_executable("neocmake") == "neocmakelsp")
assert(tools.find_executable(nil, { "missing", "neocmakelsp" }) == "neocmakelsp")

local message, level
vim.notify_once = function(text, severity)
  message, level = text, severity
end
assert(tools.ensure_executable("clangd", nil, "clangd LSP") == nil)
assert(message == "clangd LSP needs clangd; action stopped" and level == vim.log.levels.ERROR)
assert(tools.ensure_executable(nil, { "missing" }, "Tool", true) == nil)
assert(message == "Tool needs missing; using fallback" and level == vim.log.levels.WARN)
print("Neovim executable lookup order and diagnostics passed")
