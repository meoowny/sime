vim.opt.shadafile = 'NONE'

local map = vim.keymap.set
map({"i", "c"}, "<C-s>", "<C-^>")
map({"n"}, "<C-s>", "a<C-^><ESC>")
require"nvim-sime".setup{db_path = "db/trie.bin", db_mode="r", ignore_mismatch = true}
-- require"nvim-sime".setup{db_path = "db", db_mode="r"}
