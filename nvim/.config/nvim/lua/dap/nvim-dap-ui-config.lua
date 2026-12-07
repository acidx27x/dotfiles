require("dapui").setup({
  floating = {
    border = "rounded",
  },
})

local dap, dapui = require("dap"), require("dapui")

local function open_on_start(session)
  -- A queued response may arrive after the adapter has closed the session.
  if not session.closed then
    dapui.open()
  end
end

dap.listeners.before.attach.dapui_config = open_on_start
dap.listeners.before.launch.dapui_config = open_on_start
dap.listeners.on_session.dapui_config = function(previous, current)
  if previous and not current then
    -- Adapter disconnects can clear the session from a libuv callback.
    vim.schedule(function()
      if not dap.session() then
        dapui.close()
      end
    end)
  end
end
dap.listeners.before.event_exited.dapui_config = function()
  dapui.close()
end
