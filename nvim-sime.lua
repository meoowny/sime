--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local Sime = require "sime"

local db
local M = {}
local config = {
  db_path = vim.fn.stdpath('config') .. '/db',
  db_mode = 'r',
  im_name = "sime", -- table name
  punc = {        -- punc should include as much as keys
    [' '] = ' ', ['\t'] = '\t', ['`'] = '`', ['~'] = '·',
    ['.'] = '。', [','] = '，', ['/'] = '/', [';'] = '；', ['\''] = { '‘', '’' },
    ['<'] = '《', ['>'] = '》', ['?'] = '？', [':'] = '：', ['\"'] = { '“', '”' },
    ['['] = '【', [']'] = '】', ['\\'] = '、', ['-'] = '-', ['='] = '=',
    ['{'] = '〖', ['}'] = '〗', ['|'] = '|', ['_'] = '——', ['+'] = '+',
    ['!'] = '！', ['@'] = '@', ['#'] = '#', ['$'] = '￥', ['%'] = '%',
    ['^'] = '……', ['&'] = '&', ['*'] = '*', ['('] = '（', [')'] = '）',
  },
}

local convert = {
  ['<ESC>'] = '\027', ['<CR>'] = '\n', ['<SPACE>'] = ' ', ['<TAB>'] = '\t', ['<BS>'] = '\b', ['<C-H>'] = '\b',
}

local popup_bar = {}
local popup_opts = {
  id = 1,
  virt_lines = { popup_bar },
  virt_lines_above = false,
  virt_text_pos = "overlay",
}

-- handle the output table, including displaying candidate bar
local function handler(im, input)
  local ch = convert[input] or input
  return function()
    ---@type Output
    local output = im(ch)

    local input_header = string.format("%-4s", output.input or '')
    local prompt = input_header .. '|'
    for k, _ in pairs(popup_bar) do popup_bar[k] = nil end
    popup_bar[1] = { input_header, "PmenuSel" }
    for i, v in ipairs(output.display) do
      local piece = ' ' .. tostring(i) .. ' ' .. v
      popup_bar[i + 1] = { piece, "Pmenu" }
      prompt = prompt .. piece
    end

    if vim.b.ns_id then
      -- Get cursor position
      local current_row = vim.api.nvim_win_get_cursor(0)[1] - 1
      -- popup_opts.virt_lines_above = current_row ~= 0
      vim.api.nvim_buf_set_extmark(0, vim.b.ns_id, current_row, 0, popup_opts)
    end

    if not output.input then
      vim.cmd [[doautocmd User IMInserted]]
    else
      print(prompt)
    end
    if output.confirm then
      return output.output or input
    end
  end
end

---
--- Plugin Setup
---

local function bufSetup(user_config)
  vim.b.ns_id = vim.api.nvim_create_namespace("im" .. tonumber(vim.api.nvim_get_current_buf()))
  vim.b.keymap_name = user_config.im_name
  vim.b.im = Sime.imGenerator(db, user_config)

  -- keymap set: all puncs and letters
  for i = 33, 126 do
    vim.keymap.set('l', string.char(i), handler(vim.b.im, string.char(i)),
      { expr = true, noremap = true, buffer = false, silent = true, desc = "Input Method Keymap" })
  end
  for k, _ in pairs(convert) do
    vim.keymap.set('l', k, handler(vim.b.im, k),
      { expr = true, noremap = true, buffer = false, silent = true })
  end
end

function M.setup(user_config)
  config = vim.tbl_deep_extend('force', config, user_config or {})
  db = Sime.Dict.new(config.db_path, config.db_mode)
  bufSetup(config)

  vim.keymap.set({ 'i', 'c' }, '<C-S>', '<C-^>',
    { noremap = true, buffer = false, silent = true })
  vim.keymap.set('n', '<C-S>', 'a<C-^><ESC>',
    { noremap = true, buffer = false, silent = true })
end

---
--- AutoCommand
---

vim.api.nvim_create_autocmd({ 'User' }, {
  pattern = 'IMInserted',
  callback = function()
    if vim.b.ns_id then
      vim.api.nvim_buf_clear_namespace(0, vim.b.ns_id, 0, -1)
    end
    print(' ')
  end,
})
vim.api.nvim_create_autocmd({ 'BufWinEnter' }, {
  pattern = "*",
  callback = function()
    bufSetup(config)
  end,
})

return M
-- vim: set tw=75 ts=2 sw=2 nu nuw=4 list lcs=eol\:$:
