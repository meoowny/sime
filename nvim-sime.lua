--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local Sime = require "sime"

local M = {}
local ns_id
local config = {
  db_path = vim.fn.stdpath('config') .. '/db',
  im_name = "sime", db_mode = 'r', punct = {},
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
    local prompt = output.input and (input_header .. '|') or ' '
    for k, _ in pairs(popup_bar) do popup_bar[k] = nil end
    popup_bar[1] = { input_header, "PmenuSel" }
    print(vim.iter(output.display):enumerate():fold(prompt, function (p, i, v)
      local piece = ' ' .. tostring(i) .. ' ' .. v
      popup_bar[i + 1] = { piece, "Pmenu" }
      return p .. piece
    end))

    if ns_id then
      local current_row = vim.api.nvim_win_get_cursor(0)[1] - 1
      vim.api.nvim_buf_set_extmark(0, ns_id, current_row, 0, popup_opts)
      if not output.input then
        vim.api.nvim_buf_clear_namespace(0, ns_id, 0, -1)
      end
    end

    if output.confirm then
      return output.output or input
    end
  end
end

---
--- Plugin Setup
---

function M.setup(user_config)
  config = vim.tbl_deep_extend('force', config, user_config or {})
  local db = Sime.Dict.new(config.db_path, config.db_mode)
  local im = Sime.imGenerator(db, config.punct)
  ns_id = vim.api.nvim_create_namespace("im")
  vim.b.keymap_name = config.im_name

  vim.keymap.set({ 'i', 'c' }, '<C-S>', '<C-^>')
  vim.keymap.set('n', '<C-S>', 'a<C-^><ESC>')

  -- keymap set: all puncs and letters
  for i = 33, 126 do
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, _ in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k), { expr = true })
  end
end

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
