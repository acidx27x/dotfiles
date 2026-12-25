local defaults = require("core.paths").defaults
local M = {}

function M.detect_mux()
  if (vim.env.TMUX or "") ~= "" and vim.fn.executable("tmux") == 1 then
    return "tmux"
  end
  if (vim.env.ZELLIJ or "") ~= "" and vim.fn.executable("zellij") == 1 then
    return "zellij"
  end
  return nil
end

function M.find_executable(key, candidates)
  local override = key and _G.Paths[key]
  if type(override) == "string" and vim.fn.executable(override) == 1 then
    return override
  end
  local default = key and defaults[key]
  if default and default ~= override and vim.fn.executable(default) == 1 then
    return default
  end
  for _, command in ipairs(candidates or {}) do
    if vim.fn.executable(command) == 1 then
      return command
    end
  end
end

function M.ensure_executable(key, candidates, feature, fallback)
  local command = M.find_executable(key, candidates)
  if command then
    return command
  end
  vim.notify_once(
    ("%s needs %s%s"):format(
      feature,
      key or table.concat(candidates, " or "),
      fallback and "; using fallback" or "; action stopped"
    ),
    fallback and vim.log.levels.WARN or vim.log.levels.ERROR,
    { title = "External tools" }
  )
  return nil
end

return M
