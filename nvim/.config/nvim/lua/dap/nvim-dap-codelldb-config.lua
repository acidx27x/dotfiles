local dap = require("dap")
local pick_executable_command = "${command:pickExecutable}"

local function pick_executable(config, on_config)
  if config.program ~= pick_executable_command then
    on_config(config)
    return
  end

  local directory = vim.fn.input({
    prompt = "Executable directory: ",
    default = ".",
    completion = "dir",
  })
  if directory == "" then
    return
  end

  local path = vim.uv.fs_realpath(vim.fs.abspath(directory))
  if not path or vim.fn.isdirectory(path) == 0 then
    vim.notify("No such executable directory: " .. directory, vim.log.levels.WARN)
    return
  end

  local programs = {}
  for name, kind in vim.fs.dir(path, { depth = math.huge }) do
    if
      (kind == "file" or kind == "link") and vim.fn.executable(vim.fs.joinpath(path, name)) == 1
    then
      table.insert(programs, name)
    end
  end
  if #programs == 0 then
    vim.notify("No executables found in " .. path, vim.log.levels.WARN)
    return
  end

  vim.ui.select(programs, { prompt = "Select executable: " }, function(program)
    if program then
      config.program = vim.fs.joinpath(path, program)
      on_config(config)
    end
  end)
end

local expand_variables = dap.listeners.on_config["dap.expand_variable"]
dap.listeners.on_config["dap.expand_variable"] = function(config)
  if
    (config.type == "lldb" or config.type == "codelldb")
    and config.request == "launch"
    and config.program == "${command:pickFile}"
  then
    -- Let the adapter prompt after the launch configuration is prepared.
    config = vim.tbl_extend("force", config, { program = pick_executable_command })
  end
  return expand_variables(config)
end

dap.adapters.codelldb = function(callback)
  local command =
    require("core.tools").ensure_executable("codelldb", { "codelldb" }, "Debug session")
  if not command then
    return
  end
  callback({
    type = "server",
    port = "${port}",
    enrich_config = pick_executable,
    executable = {
      command = command,
      args = { "--port", "${port}" },
      detached = vim.uv.os_uname().sysname ~= "Windows_NT",
    },
  })
end
dap.adapters.lldb = dap.adapters.codelldb

local launch = {
  name = "CodeLLDB: Launch file",
  type = "codelldb",
  request = "launch",

  program = "${command:pickFile}",
  args = {}, -- TODO get input from user
  cwd = "${workspaceFolder}",
  preRunCommands = { "breakpoint set --name main" },
}

local attach = {
  name = "CodeLLDB: Attach process",
  type = "codelldb",
  request = "attach",

  pid = require("dap.utils").pick_process,
  args = {}, -- TODO get input from user
  cwd = "${workspaceFolder}",
  waitFor = true,
}

dap.configurations.c = { launch, attach }
dap.configurations.cpp = { launch, attach }

-- base launch json
-- {
--     "version": "0.2.0",
--     "configurations": [
--         {
--             "type": "codelldb",
--             "request": "launch",
--             "name": "test_name",
--             "program": "path/to/file",
--             "args": [],
--             "preRunCommands": ["breakpoint set --name main"],
--             "cwd": "${workspaceFolder}",
--             "console": "integratedTerminal"
--         }
--     ]
-- }
--
