vim.cmd [[set nosmd sdf=NONE]]

-- https://github.com/ellisonleao/gruvbox.nvim
require("gruvbox").setup({
  transparent_mode = true,
}).load()
-- https://github.com/echasnovski/mini.statusline
require("statusline").setup()
require("sime").setup()
