vim.opt.shadafile = 'NONE'
vim.opt.iminsert = 1
vim.opt.statusline = [[%<%f %h%m%r%=[%{%v:lua.require'nvim-sime'.mode()%}] %-14.(%l,%c%V%) %P]]

local map = vim.keymap.set
map({"n"}, "<C-s>", require("nvim-sime").toggle)
require"nvim-sime".setup {
  zh = {
    dicts = {
      {db_path = "db/zh.bin", db_mode="r"},
      {db_path = "db/cell.bin", db_mode="r"},
    },
    -- enable_sentence = true, max_code_len = 0,
  },
  en = {db_path = "db/en.bin", db_mode="r"},
  reverse_lookup = {
    db_path = "db/py.bin",
    db_mode="r",
    enable_sentence = true,
    alphabet = "abcdefghijklmnopqrstuvwxyz"
  },
  switches = {ignore_mismatch = true, ascii_mode = false},
  toggle_key = '<C-s>',
  toggle_event = {
    function()
      vim.api.nvim__redraw({ statusline = true })
    end,
  },
  style = {
    -- show_candidates = false,
    preedit_type = "both",
    preedit_style = "overlay",
  },
}
