local map = require("core.keymap")

-- Key mappings
vim.g.mapleader = " " -- Set leader key to space
vim.g.maplocalleader = " " -- Set local leader key (NEW)
local alt_modifier = vim.uv.os_uname().sysname == "Darwin" and "M" or "A"

map({ "n", "v" }, "<Space>", "<Nop>", "leader prefix")

-- Bash-style command-line navigation
map("c", "<C-a>", "<Home>", "cmdline: move to start")
map("c", "<C-b>", "<Left>", "cmdline: move left")
map("c", "<C-f>", "<Right>", "cmdline: move right")
map("c", ("<%s-b>"):format(alt_modifier), "<C-Left>", "cmdline: move back a word")
map("c", ("<%s-f>"):format(alt_modifier), "<C-Right>", "cmdline: move forward a word")
map("c", "<C-x><C-e>", "<C-f>", "cmdline: open command-line window")

-- Normal mode mappings
map("n", "<leader>ns", ":nohlsearch<CR>", "hlsearch: clear")
map("n", "<leader>vc", ":setlocal cursorcolumn!<CR>", "view: toggle cursor column")

-- MiniMove uses <C-l>, so keep multicursor clearing on a separate key.
if vim.fn.has("nvim-0.13") == 1 then
  map("n", "<leader>mc", function()
    local namespace = vim.api.nvim_create_namespace("nvim.multicursor")
    vim.api.nvim_buf_clear_namespace(0, namespace, 0, -1)
  end, "multicursor: clear")
end

-- Center screen when jumping
map("n", "n", "nzzzv", "search: next result (centered)")
map("n", "N", "Nzzzv", "search: previous result (centered)")

map("n", "<C-d>", "<C-d>zz", "page move: down (centered)")
map("n", "<C-u>", "<C-u>zz", "page move: up (centered)")

-- Delete without yanking
--map({ "n", "v" }, "<leader>d", '"_d', "edit: delete without yanking")

-- Group prefixes
map("n", "<leader>a", "<Nop>", "+Auto-save")
map("n", "<leader>as", "<Nop>", "+Auto-save")
map("n", "<leader>b", "<Nop>", "+Buffers")
map({ "n", "v" }, "<leader>c", "<Nop>", "+Directory and formatting")
map({ "n", "v" }, "<leader>d", "<Nop>", "+Debug")
map("n", "<leader>e", "<Nop>", "+Diagnostics")
map({ "n", "x" }, "<leader>f", "<Nop>", "+Files")
map("n", "<leader>g", "<Nop>", "+Git")
map("n", "<leader>h", "<Nop>", "+Harpoon")
map({ "n", "x" }, "<leader>i", "<Nop>", "+Indentation")
map("n", "<leader>m", "<Nop>", "+MiniFiles and multicursor")
map({ "n", "v" }, "<leader>n", "<Nop>", "+Notifications and view")
map({ "n", "v" }, "<leader>o", "<Nop>", "+Oil file browser")
map({ "n", "v" }, "<leader>p", "<Nop>", "+Pickers")
map("n", "<leader>pl", "<Nop>", "+LSP pickers")
map("n", "<leader>r", "<Nop>", "+Config")
map("n", "<leader>s", "<Nop>", "+Windows")
map("n", "<leader>t", "<Nop>", "+Terminal and whitespace")
map({ "n", "v" }, "<leader>v", "<Nop>", "+View")
map("n", "<leader>w", "<Nop>", "+Sessions")
map({ "n", "x" }, "<leader>x", "<Nop>", "+Text operators")

-- Buffer navigation
map("n", "<leader>bd", function()
  require("mini.bufremove").delete(0, false)
end, "buffer: delete and preserve layout")
map("n", "<leader>bn", ":bnext<CR>", "buffer: next")
map("n", "<leader>bp", ":bprevious<CR>", "buffer: previous")
map("n", "<leader>bb", "<C-^>", "buffer: alternate")

-- Better window navigation
map("n", "<leader>q", ":close<CR>", "window: close")
map("n", "<leader>Q", ":quit<CR>", "window: quit")

map("n", ("<%s-h>"):format(alt_modifier), function()
  require("smart-splits").move_cursor_left()
end, "window: move left")
map("n", ("<%s-j>"):format(alt_modifier), function()
  require("smart-splits").move_cursor_down()
end, "window: move down")
map("n", ("<%s-k>"):format(alt_modifier), function()
  require("smart-splits").move_cursor_up()
end, "window: move up")
map("n", ("<%s-l>"):format(alt_modifier), function()
  require("smart-splits").move_cursor_right()
end, "window: move right")

-- Splitting & Resizing
map("n", "<leader>sv", ":vsplit<CR>", "window: split vertically")
map("n", "<leader>sh", ":split<CR>", "window: split horizontally")

local function normal_window_count()
  local count = 0
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(win).relative == "" then
      count = count + 1
    end
  end
  return count
end

map("n", "<leader>st", function()
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    vim.cmd("tab split")
    vim.api.nvim_win_close(win, true)
  elseif normal_window_count() > 1 then
    vim.cmd("wincmd T")
  else
    vim.cmd("tab split")
  end
end, "window: move to new tab")

map("n", "<leader>sf", function()
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    for _, target in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.api.nvim_win_get_config(target).relative == "" then
        vim.api.nvim_win_set_config(win, { split = "right", win = target })
        return
      end
    end
  end

  local width = math.max(1, math.floor(vim.o.columns * 0.8))
  local height = math.max(1, math.floor(vim.o.lines * 0.7))
  local config = {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    border = "rounded",
  }
  if normal_window_count() == 1 then
    vim.api.nvim_open_win(vim.api.nvim_win_get_buf(win), true, config)
  else
    vim.api.nvim_win_set_config(win, config)
  end
end, "window: toggle float or split")

map("n", "<leader>sH", "<C-w>H", "window: move split left")
map("n", "<leader>sJ", "<C-w>J", "window: move split bottom")
map("n", "<leader>sK", "<C-w>K", "window: move split top")
map("n", "<leader>sL", "<C-w>L", "window: move split right")
map("n", "<leader>sx", "<C-w>x", "window: exchange splits")
map("n", "<leader>s=", "<C-w>=", "window: equalize splits")

map("n", ("<%s-Up>"):format(alt_modifier), function()
  require("smart-splits").resize_up()
end, "window: resize up")
map("n", ("<%s-Down>"):format(alt_modifier), function()
  require("smart-splits").resize_down()
end, "window: resize down")
map("n", ("<%s-Right>"):format(alt_modifier), function()
  require("smart-splits").resize_right()
end, "window: resize right")
map("n", ("<%s-Left>"):format(alt_modifier), function()
  require("smart-splits").resize_left()
end, "window: resize left")

-- Move focused floating windows
local function float_move(drow, dcol)
  local win = vim.api.nvim_get_current_win()
  local cfg = vim.api.nvim_win_get_config(win)
  if cfg.relative ~= "" then
    cfg.row = cfg.row + drow
    cfg.col = cfg.col + dcol
    vim.api.nvim_win_set_config(win, cfg)
  else
    vim.notify(
      "this keymap is used for moving focused floating window",
      vim.log.levels.WARN,
      { title = "User Keymaps", timeout = 1000 }
    )
  end
end

map("n", ("<%s-w>"):format(alt_modifier), function()
  float_move(-1, 0)
end, "window: move floating window up")
map("n", ("<%s-s>"):format(alt_modifier), function()
  float_move(1, 0)
end, "window: move floating window down")
map("n", ("<%s-a>"):format(alt_modifier), function()
  float_move(0, -2)
end, "window: move floating window left")
map("n", ("<%s-d>"):format(alt_modifier), function()
  float_move(0, 2)
end, "window: move floating window right")

-- Better indenting in visual mode
-- now use mini.move in both modes
-- map("v", "<", "<gv", "edit: indent left and reselect")
-- map("v", ">", ">gv", "edit: indent right and reselect")

map(
  "n",
  "<leader>is",
  ":setlocal expandtab<CR>:.retab -indentonly<CR>",
  "indent: convert line to spaces"
)
map(
  "n",
  "<leader>it",
  ":setlocal noexpandtab<CR>:.retab! -indentonly<CR>",
  "indent: convert line to tabs"
)

local function reselect_lines(command)
  return function()
    return command .. (vim.fn.mode() == "V" and "gv" or "gvV")
  end
end

map(
  "x",
  "<leader>is",
  reselect_lines(":<C-u>setlocal expandtab | '<,'>retab -indentonly<CR>"),
  "indent: convert selected lines to spaces",
  { expr = true }
)
map(
  "x",
  "<leader>it",
  reselect_lines(":<C-u>setlocal noexpandtab | '<,'>retab! -indentonly<CR>"),
  "indent: convert selected lines to tabs",
  { expr = true }
)

map("n", "<leader>fu", ":%s/\\r$//e<CR>:setlocal ff=unix<CR>", "file: convert line endings to Unix")
map(
  "x",
  "<leader>fu",
  reselect_lines(":s/\\r$//e<CR>"),
  "file: remove CR from selected lines",
  { expr = true }
)

local encodings = {
  { label = "UTF-8", value = "utf-8" },
  { label = "UTF-8 with BOM", value = "utf-8", bomb = true },
  { label = "US-ASCII", value = "ascii" },
  { label = "Western (Latin-1)", value = "latin1" },
  { label = "Cyrillic (Windows-1251)", value = "cp1251" },
  { label = "Other..." },
}

local function pick_encoding(action, bufnr)
  vim.ui.select(encodings, {
    prompt = action .. ":",
    format_item = function(item)
      return item.label
    end,
  }, function(item)
    if not item then
      return
    end

    local function apply(encoding, bomb)
      if not encoding or not encoding:match("^[%w_-]+$") then
        vim.notify("Enter a valid encoding name", vim.log.levels.WARN)
        return
      end

      vim.api.nvim_buf_call(bufnr, function()
        if action == "Save with Encoding" then
          vim.bo.fileencoding = encoding
          vim.bo.bomb = bomb or false
          vim.cmd.write()
        else
          local force = false
          if vim.bo.modified then
            local choice =
              vim.fn.confirm("Unsaved changes before reopening:", "&Save\n&Discard\n&Cancel", 3)
            if choice == 1 then
              vim.cmd.write()
            elseif choice == 2 then
              force = true
            else
              return
            end
          end
          vim.cmd((force and "edit! ++enc=" or "edit ++enc=") .. encoding)
          -- EditorConfig may reset fileencoding after the read.
          local modified = vim.bo.modified
          vim.bo.fileencoding = encoding
          if not modified then
            vim.bo.modified = false
          end
        end
      end)
    end

    if item.value then
      apply(item.value, item.bomb)
    else
      vim.ui.input({ prompt = "Encoding: " }, function(value)
        if value ~= nil then
          apply(value)
        end
      end)
    end
  end)
end

map("n", "<leader>fe", function()
  local bufnr = vim.api.nvim_get_current_buf()
  vim.ui.select(
    { "Save with Encoding", "Reopen with Encoding" },
    { prompt = "Encoding:" },
    function(action)
      if action then
        pick_encoding(action, bufnr)
      end
    end
  )
end, "file: choose encoding action")

map("n", "<leader>fl", function()
  local bufnr = vim.api.nvim_get_current_buf()
  vim.ui.select({ "LF", "CRLF" }, { prompt = "Line endings:" }, function(choice)
    if not choice then
      return
    end
    vim.api.nvim_buf_call(bufnr, function()
      vim.cmd([[%s/\r$//e]])
      vim.bo.fileformat = choice == "LF" and "unix" or "dos"
      vim.cmd.write()
    end)
  end)
end, "file: choose line endings")

-- Quick config editing
map("n", "<leader>rc", function()
  local path = vim.fn.stdpath("config") .. "/init.lua"
  vim.cmd("edit " .. path)
end, "utils: open nvim config")

-- Copy Full File-Path
map("n", "<leader>fp", function()
  local path = vim.fn.expand("%:p")
  vim.fn.setreg("+", path)
  print("file:", path)
end, "utils: copy current full file path")

map("n", "<leader>fd", function()
  if vim.api.nvim_buf_get_name(0) == "" then
    vim.notify("<leader>fd: current buffer has no filename", vim.log.levels.WARN)
    return
  end
  local path = vim.fn.expand("%:p:h")
  vim.fn.setreg("+", path)
  print("directory:", path)
end, "utils: copy current file's directory")

-- Terminal window
map("n", "<leader>tt", ":tabnew | terminal<CR>", "terminal: open in tab")
map("n", "<leader>tv", ":vnew | terminal<CR>", "terminal: open in split vertically")
map("n", "<leader>th", ":new | terminal<CR>", "terminal: open in split horizontally")
map("n", "<leader>tb", function()
  require("core.tui").launch("broot")
end, "terminal: Broot")
map("n", "<leader>ty", function()
  require("core.tui").launch("yazi")
end, "terminal: Yazi")
map("n", "<leader>tg", function()
  require("core.tui").launch("lazygit")
end, "terminal: Lazygit")

-- Open buffer in tab with number
vim.api.nvim_create_user_command("BTab", function(opts)
  local bufnum = opts.args:match("^%d+$") and tonumber(opts.args)
  if not bufnum or bufnum < 1 or not vim.tbl_contains(vim.api.nvim_list_bufs(), bufnum) then
    vim.notify("BTab: enter an existing positive buffer number", vim.log.levels.ERROR)
    return
  end

  vim.cmd("tab sbuffer " .. bufnum)
end, {
  nargs = 1,
  complete = function(arglead)
    local buffers = {}
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      local id = tostring(buf)
      if id:sub(1, #arglead) == arglead then
        buffers[#buffers + 1] = id
      end
    end
    return buffers
  end,
  desc = "cmdline: open buffer by number in a tab",
})
vim.cmd("cabbrev btab BTab")

-- Change cwd to the current buffer's directory
local function change_buffer_directory(command, lhs)
  local bufname = vim.api.nvim_buf_get_name(0)
  local path = bufname ~= "" and vim.fn.expand("%:p:h") or vim.fn.getcwd()
  if vim.fn.isdirectory(path) == 1 then
    vim.cmd(command .. " " .. vim.fn.fnameescape(path))
  else
    vim.notify(
      lhs .. ": no valid directory found, at '" .. path .. "'",
      vim.log.levels.WARN,
      { title = "User Keymaps", timeout = 1000 }
    )
  end
end

map("n", "<leader>cd", function()
  change_buffer_directory("lcd", "<leader>cd")
end, "buffer: change local cwd to current buffer's directory")

map("n", "<leader>cD", function()
  change_buffer_directory("tcd", "<leader>cD")
end, "buffer: change tab cwd to current buffer's directory")

map("n", "<leader>cg", function()
  vim.cmd("cd " .. vim.fn.fnameescape(vim.fn.getcwd(-1, -1)))
end, "editor: restore global cwd inheritance")

-- Better pwd info
local function print_workdir(scope, path)
  if path == "" then
    print(scope .. ": [none]")
  else
    print(scope .. ": " .. path)
  end
end

-- Global CWD
vim.api.nvim_create_user_command("Cwd", function()
  local path = vim.fn.getcwd(-1, -1)
  print_workdir("Global", path)
end, { desc = "editor: show global working directory" })

-- Tab-local CWD
vim.api.nvim_create_user_command("Twd", function()
  local path = vim.fn.getcwd(-1, 0)
  print_workdir("Tab", path)
end, { desc = "editor: show tab-local working directory" })

-- Window-local CWD
vim.api.nvim_create_user_command("Lwd", function()
  local path = vim.fn.getcwd()
  print_workdir("Window", path)
end, { desc = "editor: show window-local working directory" })

-- Better ctags support
vim.api.nvim_create_user_command("CTags", function(opts)
  local executable =
    require("core.tools").ensure_executable("ctags", { "ctags-universal", "ctags" }, "CTags")
  if not executable then
    return
  end
  local args = opts.fargs
  local langs = {}
  local exclude = { "build", "dist", "run" }
  local tagfile = ".tags"

  -- Parse arguments
  for _, arg in ipairs(args) do
    local key, val = arg:match("(%w+)=([%w%+]+)")
    if key == "lang" then
      table.insert(langs, val)
    elseif key == "exclude" then
      table.insert(exclude, val)
    end
  end

  if #langs == 0 then
    vim.notify(
      "no languages provided. use :CTags lang=<language>",
      vim.log.levels.ERROR,
      { title = "User Keymaps", timeout = 1000 }
    )
    return
  end

  -- Construct the ctags command
  local cmd = { executable, "-R", "-f", tagfile }
  table.insert(cmd, "--languages=" .. table.concat(langs, ","))

  for _, ex in ipairs(exclude) do
    table.insert(cmd, "--exclude=" .. ex)
  end

  table.insert(cmd, ".") -- better set dir in the end

  local cwd = vim.fn.getcwd()
  vim.system(cmd, { cwd = cwd, text = true }, function(result)
    vim.schedule(function()
      local message = result.code == 0
          and ("tags generated successfully to '" .. vim.fs.joinpath(cwd, tagfile) .. "'")
        or ("CTags command failed (exit " .. result.code .. ")")
      for _, output in ipairs({ result.stdout or "", result.stderr or "" }) do
        if vim.trim(output) ~= "" then
          message = message .. "\n" .. vim.trim(output)
        end
      end
      vim.notify(message, result.code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR, {
        title = "User Keymaps",
      })
    end)
  end)
end, {
  nargs = "*",
  complete = function(_, _, _)
    return {
      "lang=CMake",
      "exclude=build",
    }
  end,
  desc = "utils: create ctags with provided languages and exclude dirs",
})
