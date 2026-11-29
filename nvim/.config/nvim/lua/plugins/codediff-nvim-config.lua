local M = {}

require("codediff").setup({
  diff = { cycle_hunks_across_files = false },
  explorer = { view_mode = "tree", visible_groups = { conflicts = false } },
  keymaps = {
    view = {
      focus_explorer = "<leader>ge",
      toggle_explorer = "<leader>gE",
      toggle_stage = false,
      stage_hunk = false,
      unstage_hunk = false,
      discard_hunk = false,
      diff_get = false,
      diff_put = false,
    },
    explorer = { stage_all = false, unstage_all = false, restore = false },
    conflict = {
      accept_incoming = false,
      accept_current = false,
      accept_both = false,
      discard = false,
      accept_all_incoming = false,
      accept_all_current = false,
      accept_all_both = false,
      discard_all = false,
      diffget_incoming = false,
      diffget_current = false,
    },
  },
})

local map = require("core.keymap")
map("n", "<leader>gt", "<cmd>CodeDiff<CR>", "git: toggle repository diff")
map("n", "<leader>gT", "<cmd>CodeDiff --staged<CR>", "git: diff staged changes")

function M.close_all()
  local api = vim.api
  local lifecycle = package.loaded["codediff.ui.lifecycle"]
  local panes = {}
  if lifecycle then
    for _, tab in ipairs(api.nvim_list_tabpages()) do
      local session = lifecycle.get_session(tab)
      if session then
        for _, buf in pairs({ session.original_bufnr, session.modified_bufnr, session.result_bufnr }) do
          panes[buf] = true
        end
        if not lifecycle.close(tab) then
          return false
        end
      end
    end
  end

  -- CodeDiff can leave hidden panels and scratch buffers after closing its tabs.
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype ~= "" then
      local name = api.nvim_buf_get_name(buf)
      local basename = vim.fs.basename(name)
      local is_panel = vim.startswith(vim.bo[buf].filetype, "codediff-")
      local is_revision = vim.startswith(name, "codediff://")
      local is_placeholder = basename:match("^CodeDiff %d+%.[12]$")
        or basename:match("^CodeDiff %d+%.inline$")
      if panes[buf] or is_panel or is_revision or is_placeholder then
        api.nvim_buf_delete(buf, {})
      end
    end
  end
  return true
end

vim.api.nvim_create_user_command("DiffView", function(opts)
  if opts.args == "close" then
    M.close_all()
  else
    vim.notify("Usage: :DiffView close", vim.log.levels.ERROR)
  end
end, {
  nargs = 1,
  complete = function()
    return { "close" }
  end,
  desc = "Close all CodeDiff views and clear their scratch buffers",
})

return M
