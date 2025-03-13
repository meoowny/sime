vim.opt.shadafile = 'NONE'

local map = vim.keymap.set
map({"i", "c"}, "<C-s>", "<C-^>")
map({"n"}, "<C-s>", "a<C-^><ESC>")
require"nime".setup{
  zh = {db_path = "../db/zh.bin", db_mode="r"},
  en = {db_path = "../db/en.bin", db_mode="r"},
  switches = {ignore_mismatch = true}
}
