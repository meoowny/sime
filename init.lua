vim.opt.shadafile = 'NONE'
vim.opt.iminsert = 1
vim.opt.statusline = [[%<%f %h%m%r%=[%{%v:lua.require'nvim-sime'.status()%}] %-14.(%l,%c%V%) %P]]

local map = vim.keymap.set
-- map({"i", "c"}, "<C-s>", "<C-^>")
-- map({"n"}, "<C-s>", "a<C-^><ESC>")
map({"i", "c"}, "<C-s>", function() require("nvim-sime").toggle() end)
map({"n"}, "<C-s>", function() require("nvim-sime").toggle() end)
require"nvim-sime".setup{
  zh = {db_path = "db/zh.bin", db_mode="r"},
  en = {db_path = "db/en.bin", db_mode="r"},
  switches = {ignore_mismatch = true, ascii_mode = false},
}
