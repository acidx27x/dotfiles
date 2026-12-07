local fzf = require("fzf-lua")

local change_search_root = {
  fn = function(_, opts)
    local cwd = opts.cwd or vim.fn.getcwd()
    local directory = vim.fn.input({
      prompt = "Search root: ",
      default = cwd,
      completion = "dir",
    })
    if directory ~= "" then
      local path = vim.uv.fs_realpath(vim.fs.abspath(directory))
      if path and vim.fn.isdirectory(path) == 1 then
        cwd = path
      else
        vim.notify("No such search directory: " .. directory, vim.log.levels.WARN)
      end
    end
    opts.__call_fn(vim.tbl_extend("force", opts.__call_opts, { cwd = cwd, resume = true }))
  end,
  reuse = true,
  desc = "change-search-root",
}

fzf.setup({
  ui_select = {},
  defaults = {
    -- Icon processing delays Windows pickers; keep MiniIcons on Unix.
    file_icons = vim.fn.has("win32") == 0 and "mini" or false,
  },
  -- Preserve the Unix fzf palette instead of Windows' terminal-dependent fallback.
  fzf_opts = {
    ["--color"] = "dark",
  },
  winopts = {
    height = 0.8,
    width = 0.8,
    row = 0.5,
    col = 0.5,
    border = "rounded",
    preview = { layout = "vertical", vertical = "up:50%", border = "rounded" },
    on_create = function(event)
      vim.keymap.set("t", "<M-o>", function()
        local win = require("fzf-lua.win")
        local position = win.__SELF():normalize_preview_layout().pos
        win.toggle_preview_cw((position == "right" or position == "down") and -1 or 1)
      end, { buffer = event.bufnr, nowait = true })
    end,
  },
  hls = {
    normal = "NormalFloat",
    border = "FloatBorder",
    preview_normal = "NormalFloat",
    preview_border = "FloatBorder",
  },
  keymap = {
    builtin = {
      true,
      ["<M-/>"] = "toggle-help",
      ["<M-z>"] = "toggle-fullscreen",
      ["<M-w>"] = "toggle-preview-wrap",
      ["<M-p>"] = "toggle-preview",
      ["<C-u>"] = false,
      ["<C-d>"] = false,
      ["<C-f>"] = "preview-page-down",
      ["<C-b>"] = "preview-page-up",
    },
    fzf = {
      true,
      ["alt-l"] = "toggle-wrap",
      ["ctrl-u"] = "half-page-up",
      ["ctrl-d"] = "half-page-down",
      ["ctrl-f"] = "preview-page-down",
      ["ctrl-b"] = "preview-page-up",
    },
  },
  files = {
    git_icons = true,
    -- Match paths relative to the picker directory, including when Oil opens it.
    git_status_cmd = {
      "git",
      "-c",
      "color.status=false",
      "-c",
      "status.relativePaths=true",
      "--no-optional-locks",
      "status",
      "--short",
      "--untracked-files=all",
    },
    fzf_opts = {
      ["--tiebreak"] = "length",
    },
    actions = {
      ["alt-c"] = change_search_root,
      ["ctrl-o"] = {
        fn = function(selected, opts)
          if not selected[1] then
            return
          end
          local entry = require("fzf-lua.path").entry_to_file(selected[1], opts)
          local oil = require("oil")
          local name = vim.fs.basename(entry.path)
          oil.open(vim.fs.dirname(entry.path), {}, function()
            for lnum = 1, vim.api.nvim_buf_line_count(0) do
              local item = oil.get_entry_on_line(0, lnum)
              if item and item.name == name then
                vim.api.nvim_win_set_cursor(0, { lnum, 0 })
                return
              end
            end
          end)
        end,
        desc = "reveal-file-in-Oil",
      },
    },
  },
  grep = {
    git_icons = true,
    rg_opts = [[--column --line-number --no-heading --color=always --smart-case --max-columns=4096 --hidden --glob "!.git" -e]],
    fzf_opts = { ["--no-hscroll"] = true },
    actions = { ["alt-c"] = change_search_root },
  },
})

local function project_markers()
  local rg = require("core.tools").ensure_executable("rg", { "rg" }, "Project marker search")
  if not rg then
    return
  end
  fzf.grep({
    prompt = "Markers> ",
    cwd = vim.fn.getcwd(),
    regex = [[\b(FIXME|ERROR|HACK|WARN|TODO|NOTE|HINT|INFO)\b]],
    cmd = vim.fn.shellescape(rg)
      .. " --glob "
      .. vim.fn.shellescape("!.git")
      .. " "
      .. fzf.config.globals.grep.rg_opts,
  })
end

local map = require("core.keymap")

map("n", "<leader>pr", fzf.resume, "Pick: resume")
map("n", "<leader>pf", fzf.files, "Pick: find files")
map("n", "<leader>pF", function()
  fzf.files({ no_ignore = true })
end, "Pick: find files including ignored")
map("n", "<leader>pg", fzf.live_grep, "Pick: find inside files with grep live")
map("x", "<leader>pg", function()
  local lines = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() })
  if #lines ~= 1 or not lines[1]:find("%S") then
    vim.notify("Live grep requires a nonblank single-line selection", vim.log.levels.WARN)
    return
  end
  fzf.live_grep({ search = lines[1] })
end, "Pick: live grep selection")
map("n", "<leader>pb", fzf.buffers, "Pick: find buffers")
map("n", "<leader>pd", fzf.diagnostics_workspace, "Pick: find diagnostic")
map("n", "<leader>ps", fzf.command_history, "Pick: find command history")
map("n", "<leader>pp", project_markers, "Pick: find project TODO markers")
map("n", "<leader>pk", fzf.keymaps, "Pick: find keymaps")
map("n", '<leader>p"', fzf.registers, "Pick: find registers")
map("n", "<leader>ph", fzf.helptags, "Pick: find help")

map("n", "<leader>plc", fzf.lsp_declarations, "Pick: find lsp declaration")
map("n", "<leader>pld", fzf.lsp_definitions, "Pick: find lsp definition")
map("n", "<leader>pls", fzf.lsp_document_symbols, "Pick: find lsp document symbol")
map("n", "<leader>pli", fzf.lsp_implementations, "Pick: find lsp implementation")
map("n", "<leader>plr", fzf.lsp_references, "Pick: find lsp references")
map("n", "<leader>plt", fzf.lsp_typedefs, "Pick: find lsp type definition")
map("n", "<leader>plS", fzf.lsp_workspace_symbols, "Pick: find lsp workspace symbol")
