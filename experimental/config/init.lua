-- sdf=NONE
vim.cmd [[set nosmd nu fo+=m,B fencs=utf-8,gb2312,cp936,gbk,gb18030,latin1 ff=unix sms tgc imi=1]]

-- CLipboard over ssh
local ssh_connection = vim.fn.getenv("SSH_CONNECTION")
if ssh_connection ~= vim.NIL then
  vim.g.clipboard = {
    name = 'OSC 52',
    copy = {
      ['+'] = require('vim.ui.clipboard.osc52').copy('+'),
      ['*'] = require('vim.ui.clipboard.osc52').copy('*'),
    },
    paste = {
      ['+'] = require('vim.ui.clipboard.osc52').paste('+'),
      ['*'] = require('vim.ui.clipboard.osc52').paste('*'),
    },
  }
end

-- https://github.com/ellisonleao/gruvbox.nvim
require("gruvbox").setup({
  transparent_mode = true,
  contrast = 'hard',
  dim_inactive = false,
}).load()
-- https://github.com/echasnovski/mini.statusline
require("statusline").setup()
require("sime").setup({
  toggle_key = '<C-s>',
  toggle_event = {function()
    vim.api.nvim__redraw({ statusline = true })
  end},
  style = {
    show_candidates = false,
    preedit_type = "preview",
    preedit_style = "inline",
  },
})
require("keymap")
