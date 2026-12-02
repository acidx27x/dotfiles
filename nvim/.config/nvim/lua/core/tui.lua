local M = {}
local lazygit

local function open_files(selection)
  local ok, err = pcall(function()
    local origin = selection.window
    for index, file in ipairs(selection.files) do
      local reuse_window = index == 1 and vim.api.nvim_win_is_valid(origin)
      local buffer = vim.fn.bufadd(file.path)
      if reuse_window then
        vim.api.nvim_set_current_win(origin)
        vim.cmd.buffer(tostring(buffer))
      else
        vim.cmd(("tab sbuffer %d"):format(buffer))
      end
      vim.bo[buffer].buflisted = true
      if file.line then
        vim.api.nvim_win_set_cursor(
          0,
          { math.min(file.line, vim.api.nvim_buf_line_count(buffer)), 0 }
        )
        vim.cmd.normal({ args = { "zv" }, bang = true })
      end
      if index == 1 then
        origin = vim.api.nvim_get_current_win()
      end
    end
    vim.api.nvim_set_current_win(origin)
  end)
  return ok and "" or err
end

function M.launch(tool)
  if tool == "lazygit" and lazygit and vim.api.nvim_win_is_valid(lazygit.window) then
    vim.api.nvim_win_set_config(lazygit.window, { hide = false, focusable = true })
    vim.api.nvim_set_current_win(lazygit.window)
    vim.cmd.startinsert()
    return
  end

  local launcher = vim.fn.expand("~/.config/dotfiles/tui.py")
  if vim.fn.filereadable(launcher) ~= 1 then
    vim.notify("Deploy the Git package to install " .. launcher, vim.log.levels.ERROR)
    return
  end

  local candidates = vim.fn.has("win32") == 1 and { "python", "python3" } or { "python3" }
  local python = require("core.tools").ensure_executable("python", candidates, tool .. " launcher")
  if not python then
    return
  end

  local origin = vim.api.nvim_get_current_win()
  local path = vim.api.nvim_buf_get_name(0)
  local cwd = vim.fn.getcwd()
  if vim.bo.buftype == "" and path ~= "" then
    local directory = vim.fs.dirname(path)
    if directory and vim.fn.isdirectory(directory) == 1 then
      cwd = directory
    end
  end

  local command = { python, launcher, "nvim", tool, cwd }
  local job_opts = { term = true, cwd = cwd }
  local selection
  if tool == "lazygit" then
    local server = vim.v.servername
    if server == "" then
      vim.notify("Neovim's RPC server is unavailable", vim.log.levels.ERROR)
      return
    end
    vim.list_extend(
      command,
      { "--server", server, "--window", tostring(origin), "--nvim", vim.v.progpath }
    )
  else
    selection = vim.fn.tempname()
    vim.list_extend(command, { "--selection-file", selection })
  end

  local width = math.max(1, math.floor(vim.o.columns * 0.9))
  local height = math.max(1, math.floor(vim.o.lines * 0.85))
  local buffer = vim.api.nvim_create_buf(false, false)
  local window = vim.api.nvim_open_win(buffer, true, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
  })
  vim.bo[buffer].bufhidden = "wipe"

  job_opts.on_exit = function(_, status)
    if lazygit and lazygit.window == window then
      lazygit = nil
    end
    if vim.api.nvim_win_is_valid(window) and vim.api.nvim_win_get_buf(window) == buffer then
      if status ~= 0 then
        local failure = tool .. " exited with status " .. status
        for _, line in ipairs(vim.api.nvim_buf_get_lines(buffer, 0, -1, false)) do
          failure = line:match("^tui: (.+)") or failure
        end
        vim.notify(failure, vim.log.levels.ERROR)
      end
      vim.api.nvim_win_close(window, true)
    end
    if selection and vim.fn.filereadable(selection) == 1 then
      local data = vim.fn.readfile(selection)[1]
      vim.fn.delete(selection)
      if status ~= 0 then
        return
      end
      local err = open_files({ window = origin, files = vim.json.decode(data) })
      if err ~= "" then
        vim.notify(err, vim.log.levels.ERROR)
      end
    end
  end

  local job = vim.fn.jobstart(command, job_opts)
  if job <= 0 then
    vim.api.nvim_win_close(window, true)
    vim.notify("Could not start " .. tool, vim.log.levels.ERROR)
    return
  end
  if tool == "lazygit" then
    lazygit = { window = window, origin = origin }
  end
  vim.cmd.startinsert()
end

function M.open(selection)
  local err = open_files(selection)
  if
    err == ""
    and lazygit
    and lazygit.origin == selection.window
    and vim.api.nvim_win_is_valid(lazygit.window)
  then
    vim.api.nvim_win_set_config(lazygit.window, { hide = true, focusable = false })
  end
  return err
end

return M
