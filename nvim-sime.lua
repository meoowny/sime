--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local Sime = require "sime"
local KeyCode = Sime.KeyCode
local Dict = Sime.Dict
local Engine = Sime.Engine

local M = { buf_id = 0, win_id = 0 }
local config = {
  zh = {
    db_path = vim.fn.stdpath('config') .. '/db/trie.bin',
    db_mode = 'r',
  },
  en = {
    db_path = vim.fn.stdpath('config') .. '/db/en.bin',
    db_mode = 'r',
  },
  switches = {
    ignore_mismatch = true,
    use_space = true,
  },
  im_name = "sime", punct = {},
}
local buf_config = { -- set height and width below
  relative = "cursor",
  style = "minimal",
  border = "rounded",
  row = 1,
  col = 0,
  zindex = 1100,
}

local function set_candidates_win(menu)
  if menu.is_composing then
    buf_config.width = #menu.input
    local selected_candidate = menu.selected_candidate > #menu.display and #menu.display or menu.selected_candidate
    local lines = vim.iter(menu.display):enumerate():map(function (i, v)
      local text = selected_candidate == i and (i .. '. [' .. v.text .. ']') or (i .. '. ' .. v.text)
      local comment = v.comment and (" >" .. v.comment) or ""
      local cand = text .. comment
      buf_config.width = math.max(buf_config.width, vim.fn.strdisplaywidth(cand) + 1)
      return cand
    end):totable()

    local mode = vim.fn.mode()
    if mode ~= "c" and mode ~= "n" then
      if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
        M.buf_id = vim.api.nvim_create_buf(false, true)
      end
      vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
      buf_config.title = menu.input
      buf_config.height = math.max(#lines, 1)
      if selected_candidate > 0 then
        vim.api.nvim_buf_add_highlight(M.buf_id, -1, "SimeSelected", selected_candidate - 1, 3, -1)
      end
      -- vim.highlight.range(M.buf_id, 1, "SimeSelected", {selected_candidate - 1, 3}, {selected_candidate - 1, buf_config.width + 3}, {}) -- 1 的 ns_id 不合适
      if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
        M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
      else
        vim.api.nvim_win_set_config(M.win_id, buf_config)
      end
    else
      vim.notify_once(("%-4s| %s"):format(menu.input, table.concat(lines, ' ')))
    end
  else
    if M.win_id ~= 0 and vim.api.nvim_win_is_valid(M.win_id) then
      vim.api.nvim_win_close(M.win_id, false)
    end
    M.win_id = 0
  end
end

local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    local output = im:processKey(ch)
    vim.schedule(function()
      set_candidates_win(im:getMenu())
    end)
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
    ['<C-n>'] = KeyCode.Down, ['<C-p>'] = KeyCode.Up,
  }
  vim.b.keymap_name = config.im_name

  vim.api.nvim_set_hl(0, "SimeSelected", {fg = "#66ccff"})
  for i = 33, 126 do -- keymap set: all puncs and letters
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
end

vim.api.nvim_create_user_command("SimeDump", function(opts)
  local dict = Dict.new("w")
  local lines = io.lines(opts.fargs[1])
  local counter = 0

  local function run_step()
    local line = lines()
    if line ~= nil then
      local pair = vim.split(line, ' ')
      dict:push(pair[1], pair[2])
      counter = counter + 1
      if counter % 1000 == 0 then print(tostring(counter) .. " lines pushed...") end
      vim.defer_fn(run_step, 0)
    else
      vim.defer_fn(function()
        dict:dump(opts.fargs[2] or config.db_path)
        M.setup()
        vim.notify("All dumped")
      end, 0)
    end
  end

  run_step()
end, { nargs = "+", complete = "file" })

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
