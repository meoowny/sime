--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local Sime = require "sime"

local M = { buf_id = 0, win_id = 0 }
local config = {
  db_path = vim.fn.stdpath('config') .. '/db',
  im_name = "sime", db_mode = 'r', punct = {},
}
local buf_config = { -- set height and width below
  relative = "cursor",
  style = "minimal",
  border = "rounded",
  row = 1,
  col = 0,
}

local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    local output = im(ch)

    if output.input then
      local win_width = #output.input
      local lines = vim.iter(output.display):enumerate():map(function (i, v)
        local cand = i .. ' ' .. v
        win_width = math.max(win_width, #cand)
        return cand
      end):totable()

      if vim.fn.mode() ~= "c" then
        if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
          M.buf_id = vim.api.nvim_create_buf(false, true)
        end
        vim.schedule(function()
          vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
          buf_config.title = output.input
          buf_config.height = math.max(#lines, 1)
          buf_config.width = win_width
          if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
            M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
          else
            vim.api.nvim_win_set_config(M.win_id, buf_config)
          end
        end)
      else
        print(string.format("%-4s", output.input) .. '| ' .. table.concat(lines, ' '))
      end
    else
      -- print(' ')
      vim.schedule(function()
        if M.win_id ~= 0 and vim.api.nvim_win_is_valid(M.win_id) then
          vim.api.nvim_win_close(M.win_id, false)
        end
        M.win_id = 0
      end)
    end

    if output.confirm then
      return output.output or input
    end
  end
end

function M.setup(user_config)
  config = vim.tbl_deep_extend('force', config, user_config or {})
  local db = Sime.Dict.new(config.db_path, config.db_mode)
  local im = Sime.imGenerator(db, config.punct)
  local convert = { ['<ESC>'] = '\027', ['<CR>'] = '\n', ['<SPACE>'] = ' ', ['<TAB>'] = '\t', ['<BS>'] = '\b', ['<C-H>'] = '\b' }
  vim.b.keymap_name = config.im_name

  vim.keymap.set({ 'i', 'c' }, '<C-S>', '<C-^>')
  vim.keymap.set('n', '<C-S>', 'a<C-^><ESC>')

  for i = 33, 126 do -- keymap set: all puncs and letters
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
end

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
