--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local Sime = require "sime"
local KeyCode = Sime.KeyCode
local Datrie = Sime.Datrie
local Engine = Sime.Engine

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
  zindex = 800,
}

local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    local output = im:processKey(ch)
    local menu = im:getMenu()

    if menu.is_composing then
      buf_config.width = #menu.input
      local lines = vim.iter(menu.display):enumerate():map(function (i, v)
        local cand = menu.selected_candidate == i and (i .. '. [' .. v .. ']') or (i .. '. ' .. v)
        buf_config.width = math.max(buf_config.width, vim.fn.strdisplaywidth(cand) + 1)
        return cand
      end):totable()

      local mode = vim.fn.mode()
      if mode ~= "c" and mode ~= "n" then
        if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
          M.buf_id = vim.api.nvim_create_buf(false, true)
        end
        vim.schedule(function()
          vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
          buf_config.title = menu.input
          buf_config.height = math.max(#lines, 1)
          if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
            M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
          else
            vim.api.nvim_win_set_config(M.win_id, buf_config)
          end
        end)
      else
        vim.schedule(function()
          vim.notify_once(("%-4s| %s"):format(menu.input, table.concat(lines, ' ')))
        end)
      end
    else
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
  local im = Engine.new(config)
  local convert = {
    ['<ESC>'] = KeyCode.Esc, ['<CR>'] = KeyCode.Cr, ['<SPACE>'] = ' ', ['<TAB>'] = KeyCode.Tab, ['<BS>'] = KeyCode.Delete, ['<C-H>'] = KeyCode.Delete,
    ['<C-b>'] = KeyCode.Left, ['<C-f>'] = KeyCode.Right,
  }
  vim.b.keymap_name = config.im_name

  for i = 33, 126 do -- keymap set: all puncs and letters
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
end

vim.api.nvim_create_user_command("SimeDump", function(opts)
  local trie = Datrie.new(nil, "w")
  local lines = io.lines(opts.fargs[1])

  local function run_step()
    local line = lines()
    if line ~= nil then
      local pair = vim.split(line, ' ')
      trie:push(pair[1], pair[2])
      vim.defer_fn(run_step, 0)
    else
      vim.defer_fn(function()
        trie:dump(opts.fargs[2] or config.db_path)
        M.setup()
        vim.notify("All dumped")
      end, 0)
    end
  end

  run_step()
end, { nargs = "+", complete = "file" })

vim.api.nvim_create_user_command("SimeSingleDump", function(opts)
  local trie = Datrie.new(nil, "w")
  local lines = io.lines(opts.fargs[1])

  local function run_step()
    local line = lines()
    if line ~= nil then
      local pair = vim.split(line, ' ')
      trie:push(pair[1], pair[2])
      vim.defer_fn(run_step, 0)
    else
      vim.defer_fn(function()
        trie:dumpSingle(opts.fargs[2] or config.db_path)
        M.setup()
        vim.notify("All dumped")
      end, 0)
    end
  end

  run_step()
end, { nargs = "+", complete = "file" })

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
