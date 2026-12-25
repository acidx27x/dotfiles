-- Stage nvim-dap at its locked revision under stdpath("data") .. "/site".
-- Run from the repository root: nvim --clean -l setup/tests/nvim-codelldb.Tests.lua
vim.opt.runtimepath:prepend("nvim/.config/nvim")
vim.opt.packpath:prepend(vim.fn.stdpath("data") .. "/site")
vim.cmd.packadd("nvim-dap")
local dap = require("dap")
require("dap.nvim-dap-codelldb-config")

local project = vim.fn.tempname()
vim.fn.mkdir(project, "p")
local ok, err = pcall(function()
  local program = vim.fs.joinpath(vim.uv.fs_realpath(project), vim.fs.basename(vim.v.progpath))
  assert(vim.uv.fs_copyfile(vim.v.progpath, program))
  require("core.paths").paths.codelldb = program
  vim.fn.input = function()
    return project
  end
  require("dap.utils").get_processes = function()
    return { { pid = 12345, name = "fixture" } }
  end

  local prepared, aborted, failure
  dap.attach = function(_, config)
    prepared = config
  end
  vim.notify = function(message, level)
    if message == "Run aborted" then
      aborted = true
    elseif level == vim.log.levels.ERROR then
      failure = message
    end
  end
  local function run(config, cancel)
    prepared, aborted, failure = nil, false, nil
    vim.ui.select = function(items, _, callback)
      callback(not cancel and items[1] or nil)
    end
    dap.run(config)
    assert(
      vim.wait(1000, function()
        return prepared or aborted or failure
      end),
      "DAP did not finish preparing " .. config.name
    )
    assert(not failure, failure)
    return prepared
  end

  for _, filetype in ipairs({ "c", "cpp" }) do
    vim.bo.filetype = filetype
    local launch, attach = unpack(dap.configurations[filetype])
    local launched = assert(run(launch), filetype .. " launch was aborted")
    assert(launched.request == "launch" and launched.program == program and launched.pid == nil)
    local attached = assert(run(attach), filetype .. " attach was aborted")
    assert(
      attached.request == "attach" and attached.pid == 12345 and attached.program == nil,
      filetype .. " attach sent " .. vim.inspect(attached)
    )
    assert(not run(attach, true) and aborted, filetype .. " attach did not handle cancellation")
  end
end)
vim.fn.delete(project, "rf")
assert(ok, err)
print("CodeLLDB launch and attach presets passed")
