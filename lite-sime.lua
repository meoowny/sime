--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local Sime = require "sime"

local M = {}
local config = {
  db_path = vim.fn.stdpath('config') .. '/db',
  im_name = "sime", db_mode = 'r', punct = {},
}

-- handle the output table, including displaying candidate bar
local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    local output = im(ch)

    local prompt = output.input and (string.format("%-4s", output.input or '') .. '|') or ' '
    print(vim.iter(output.display):enumerate():fold(prompt, function (p, i, v)
      return p .. ' ' .. tostring(i) .. ' ' .. v
    end))

    if output.confirm then
      return output.output or input
    end
  end
end

function M.setup(user_config)
  config = vim.tbl_deep_extend('force', config, user_config or {})
  local db = Sime.Dict.new(config.db_path, config.db_mode)
  local im = Sime.imGenerator(db, user_config.punct)
  local convert = { ['<ESC>'] = '\027', ['<CR>'] = '\n', ['<SPACE>'] = ' ', ['<TAB>'] = '\t', ['<BS>'] = '\b', ['<C-H>'] = '\b' }
  vim.b.keymap_name = config.im_name

  vim.keymap.set({ 'i', 'c' }, '<C-S>', '<C-^>')
  vim.keymap.set('n', '<C-S>', 'a<C-^><ESC>')

  -- keymap set: all puncs and letters
  for i = 33, 126 do
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)),
      { expr = true, desc = "Input Method Keymap" })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
end

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$:
