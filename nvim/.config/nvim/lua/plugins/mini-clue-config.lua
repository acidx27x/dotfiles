local clue = require("mini.clue")

clue.setup({
  triggers = {
    { mode = { "n", "x" }, keys = "<Leader>" },
    { mode = "n", keys = "[" },
    { mode = "n", keys = "]" },
    { mode = "i", keys = "<C-x>" },
    { mode = { "n", "x" }, keys = "g" },
    { mode = { "n", "x" }, keys = "'" },
    { mode = { "n", "x" }, keys = "`" },
    { mode = { "n", "x" }, keys = '"' },
    { mode = { "i", "c" }, keys = "<C-r>" },
    { mode = "n", keys = "<C-w>" },
    { mode = { "n", "x" }, keys = "z" },
  },
  clues = {
    clue.gen_clues.square_brackets(),
    clue.gen_clues.builtin_completion(),
    clue.gen_clues.g(),
    clue.gen_clues.marks(),
    clue.gen_clues.registers(),
    clue.gen_clues.windows(),
    clue.gen_clues.z(),
  },
  window = { delay = 500, config = { width = 60 } },
})

vim.api.nvim_create_autocmd({ "FileType", "BufEnter", "RecordingLeave" }, {
  group = vim.api.nvim_create_augroup("MiniClueQuickfix", {}),
  desc = "Enable MiniClue in quickfix and location lists",
  callback = function(args)
    if vim.bo[args.buf].filetype ~= "qf" then
      return
    end
    clue.ensure_buf_triggers(args.buf)
    -- MiniClue consumes Enter while showing clues. Keep split jumps and scrolling available.
    pcall(vim.keymap.del, "n", "<C-w>", { buffer = args.buf })
    pcall(vim.keymap.del, { "n", "x" }, "z", { buffer = args.buf })
  end,
})
