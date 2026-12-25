-- Basic autocommands
local augroup = vim.api.nvim_create_augroup("UserConfig", {})

vim.api.nvim_create_autocmd("BufWritePre", {
  group = augroup,
  callback = function(args)
    if vim.bo[args.buf].buftype ~= "" or vim.bo[args.buf].binary then
      return
    end

    vim.api.nvim_buf_call(args.buf, function()
      MiniTrailspace.trim_last_lines()
    end)
    vim.bo[args.buf].fixendofline = true
    vim.bo[args.buf].endofline = true
  end,
  desc = "BufWritePre: keep one final newline",
})

-- Change cwd on enter
-- vim.api.nvim_create_autocmd("VimEnter", {
--   group = augroup,
--   once = true,
--   callback = function()
--     local argv = vim.fn.argv()
--     if #argv > 0 then
--       local target = argv[1]
--       local path = vim.fn.fnamemodify(target, ":p")
--       if path:match("^oil://") then
--         return
--       end
--
--       local dir
--       if vim.fn.isdirectory(path) == 1 then
--         dir = path
--       else
--         dir = vim.fn.fnamemodify(path, ":h")
--       end
--
--       vim.cmd("cd " .. vim.fn.fnameescape(dir))
--     end
--   end,
-- })

vim.api.nvim_create_autocmd("DirChanged", {
  group = augroup,
  callback = function()
    vim.notify(
      "cwd: " .. vim.fn.getcwd(),
      vim.log.levels.INFO,
      { title = "User Autocmd", timeout = 1000 }
    )
  end,
  desc = "DirChanged: notify about cwd",
})

-- Highlight yanked text
vim.api.nvim_create_autocmd("TextYankPost", {
  group = augroup,
  callback = function()
    vim.hl.on_yank()
  end,
  desc = "TextYankPost: highlight on yank",
})

-- Auto-close terminal when process exits
vim.api.nvim_create_autocmd("TermClose", {
  group = augroup,
  callback = function(args)
    if not vim.api.nvim_buf_is_valid(args.buf) or vim.b[args.buf].overseer_task then
      return
    end

    if vim.v.event.status == 0 and vim.bo[args.buf].filetype ~= "fzf" then
      vim.api.nvim_buf_delete(args.buf, {})
    end
  end,
  desc = "TermClose: close terminal buffer if process exits",
})

-- Disable line numbers in terminal
vim.api.nvim_create_autocmd("TermOpen", {
  group = augroup,
  callback = function()
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.signcolumn = "no"
  end,
  desc = "TermOpen: remove extra ui",
})

-- Auto-resize splits when window is resized
vim.api.nvim_create_autocmd("VimResized", {
  group = augroup,
  callback = function()
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
      vim.api.nvim_win_call(vim.api.nvim_tabpage_get_win(tab), function()
        vim.cmd("wincmd =")
      end)
    end
  end,
  desc = "VimResized: auto-resize splits when window is resized",
})

-- Auto-session preserves workspace folds and cursors; keep per-file views disabled.
--[[
local function is_file_buffer(bufnr)
  return vim.bo[bufnr].buftype == "" and vim.api.nvim_buf_get_name(bufnr) ~= ""
end

local function should_persist_view(bufnr)
  return is_file_buffer(bufnr)
    and not vim.wo.diff
    and not vim.g.SessionLoad
end

-- Keep per-file views separate from diff layouts and session restoration.
vim.api.nvim_create_autocmd("BufWinLeave", {
  group = augroup,
  callback = function(args)
    if should_persist_view(args.buf) then
      vim.cmd.mkview()
    end
  end,
  desc = "BufWinLeave: save file-buffer view",
})
vim.api.nvim_create_autocmd("BufWinEnter", {
  group = augroup,
  callback = function(args)
    if should_persist_view(args.buf) then
      pcall(vim.cmd.loadview)
    end
  end,
  desc = "BufWinEnter: load file-buffer view",
})
]]

-- Return to last edit position when opening files
vim.api.nvim_create_autocmd("BufReadPost", {
  group = augroup,
  callback = function()
    local mark = vim.api.nvim_buf_get_mark(0, '"')
    local lcount = vim.api.nvim_buf_line_count(0)
    if mark[1] > 0 and mark[1] <= lcount then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
  desc = "BufReadPost: return to last edit position",
})
