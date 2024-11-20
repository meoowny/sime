local datrie = require "trie"

---
--- 1. 码表加载模块
---

---@class Dict
---@field private db Datrie
local Dict = {}

function Dict:renewCandidate(env, output)
  -- 根据使用的码表 im 读取不同的文件
  local limit = 25
  local offset = 0
  local fuzzy = true

  local iter = self.db:range_query(env.input .. (fuzzy and '' or ' '))
  if iter == nil then
    print("Query failed.")
    return nil
  end

  iter:skip(offset)
  for index = 1, limit do
    local state = iter:next()
    if state == nil then break end
    -- local v = self.db:get_value(state, ' ')
    local char = string.char(unpack(self.db:get_value(state, ' ')))

    env.candidate[index] = char
    env.candidate_size = index

    local displayId = index + offset - env.page_offset
    if displayId <= env.page_size and displayId > 0 then
      output.display[displayId] = char
    end
  end
end

---comment
---@param dict_path string
---@param db_mode "r"|"w"
---@return Dict
function Dict.new(dict_path, db_mode)
  -- TODO: config for r or w mode
  local trie = datrie.new(dict_path, db_mode)
  assert(trie, "Lookup table open failed.")

  return setmetatable({ db = trie }, { __index = Dict })
end

---
--- 2. 一个简单有限状态机的实现
---

local EmptyState = {}
local ChineseState = {}
local TmpEnState = {}

---
--- General Function
---

-- TODO: characters filter

-- For output the original input chars
local function normal(state, env, _, output)
  output.output = nil
  output.confirm = true
  env:reset()
  return state
end

-- Return a callback function of the db:renewCandidate
--[[
local function updateCandidate(env, output)
  local index = 0
  -- code, char
  return function(_, char)
    index = index + 1
    env.candidate[index] = char
    env.candidate_size = index

    local displayId = index - env.page_offset
    if displayId <= env.page_size and displayId > 0 then
      output.display[displayId] = char
    end
  end
end
--]]

---
--- Empty Mode
---

EmptyState.config = {
  ['0'] = { 'number' }, ['1'] = { 'number' }, ['2'] = { 'number' }, ['3'] = { 'number' }, ['4'] = { 'number' },
  ['5'] = { 'number' }, ['6'] = { 'number' }, ['7'] = { 'number' }, ['8'] = { 'number' }, ['9'] = { 'number' },
  a = { 'letter' }, b = { 'letter' }, c = { 'letter' }, d = { 'letter' }, e = { 'letter' }, f = { 'letter' }, g = { 'letter' }, h = { 'letter' },
  i = { 'letter' }, j = { 'letter' }, k = { 'letter' }, l = { 'letter' }, m = { 'letter' }, n = { 'letter' },
  o = { 'letter' }, p = { 'letter' }, q = { 'letter' }, r = { 'letter' }, s = { 'letter' }, t = { 'letter' },
  u = { 'letter' }, v = { 'letter' }, w = { 'letter' }, x = { 'letter' }, y = { 'letter' }, z = { 'letter' },
  [','] = { 'punc' }, ['.'] = { 'punc' }, ['/'] = { 'toTmpEn' }, [';'] = { 'punc' }, ['\''] = { 'punc' },
  ['<'] = { 'punc' }, ['>'] = { 'punc' }, ['?'] = { 'punc' }, [':'] = { 'punc' }, ['\"'] = { 'punc' },
  ['['] = { 'punc' }, [']'] = { 'punc' }, ['\\'] = { 'punc' }, ['-'] = { 'punc' }, ['='] = { 'punc' },
  ['{'] = { 'punc' }, ['}'] = { 'punc' }, ['|'] = { 'punc' }, ['_'] = { 'punc' }, ['+'] = { 'punc' },
  ['!'] = { 'punc' }, ['@'] = { 'punc' }, ['#'] = { 'punc' }, ['$'] = { 'punc' }, ['%'] = { 'punc' }, ['^'] = { 'punc' },
  ['&'] = { 'punc' }, ['*'] = { 'punc' }, ['('] = { 'punc' }, [')'] = { 'punc' }, ['`'] = { 'punc' }, ['~'] = { 'punc' },
}

function EmptyState:letter(env, input, output)
  env.number_prefix = false
  if #env.input >= 4 then
    self:select(env, input, output)
  end

  env.page_offset = 0
  env.input = env.input .. input

  output.input = env.input
  env.db:renewCandidate(env, output)
  return ChineseState
end

function EmptyState:number(env, _, output)
  env.number_prefix = true
  output.confirm = true
  output.output = nil
  return EmptyState
end

function EmptyState:punc(env, input, output)
  local punc = env.config.punc
  output.confirm = true

  -- TODO: add an origin-output puncs table
  if env.number_prefix and (input == '.' or input == ':') then
    env.number_prefix = false
    output.output = nil
    return EmptyState
  end

  env.number_prefix = false
  if type(punc[input]) == 'table' then
    local state = env.punc_state[input] or 1
    env.punc_state[input] = state % #punc[input] + 1
    output.output = output.output .. punc[input][state]
  else
    output.output = output.output .. punc[input]
  end
  return EmptyState
end

function EmptyState:toTmpEn(env, _, output)
  output.confirm = true
  env.number_prefix = false
  return TmpEnState
end

---
--- Chinese Mode
---

ChineseState.config = vim.tbl_deep_extend("force", EmptyState.config, {
  ['1'] = { 'select', params = { id = 1 } }, ['2'] = { 'select', params = { id = 2 } }, ['3'] = { 'select', params = { id = 3 } },
  ['4'] = { 'select', params = { id = 4 } }, ['5'] = { 'select', params = { id = 5 } }, ['6'] = { 'select', params = { id = 6 } },
  ['7'] = { 'select', params = { id = 7 } }, ['8'] = { 'select', params = { id = 8 } }, ['9'] = { 'select', params = { id = 9 } },
  [' '] = { 'select', params = { id = 1 } }, [';'] = { 'select', params = { id = 2 } }, ['\''] = { 'select', params = { id = 3 } }, ['\t'] = { 'select', params = { id = 4 } },
  ['['] = { 'page', params = { isUp = false } }, [']'] = { 'page', params = { isUp = true } },
  -- [','] = {'page', params = {isUp = false}}, ['.'] = {'page', params = {isUp = true}},
  ['\n'] = { 'enter' }, ['\027'] = { 'clear' }, ['\b'] = { 'backspace' }, ['/'] = { 'punc' },
  -- ['+'] = {'add'}, ['-'] = {'delete'},
  A = { 'caps' }, B = { 'caps' }, C = { 'caps' }, D = { 'caps' }, E = { 'caps' }, F = { 'caps' }, G = { 'caps' },
  H = { 'caps' }, I = { 'caps' }, J = { 'caps' }, K = { 'caps' }, L = { 'caps' }, M = { 'caps' }, N = { 'caps' },
  O = { 'caps' }, P = { 'caps' }, Q = { 'caps' }, R = { 'caps' }, S = { 'caps' }, T = { 'caps' },
  U = { 'caps' }, V = { 'caps' }, W = { 'caps' }, X = { 'caps' }, Y = { 'caps' }, Z = { 'caps' },
})

ChineseState.letter = EmptyState.letter

function ChineseState:caps(env, input, output)
  self:select(env, input, output)
  output.output = output.output .. ' ' .. input
  return EmptyState
end

function ChineseState:punc(env, input, output)
  self:select(env, input, output)
  EmptyState:punc(env, input, output)
  return EmptyState
end

function ChineseState:select(env, input, output)
  local index = env.page_offset + (input and input.id or 1)
  local selected_char = index <= env.candidate_size and env.candidate[index] or ''
  env:reset()
  output:reset()

  output.confirm = true
  output.output = selected_char
  return EmptyState
end

function ChineseState:clear(env, _, output)
  output.confirm = true
  env:reset()
  return EmptyState
end

function ChineseState:backspace(env, _, output)
  local len = #env.input
  if len ~= 0 then
    env.input = env.input:sub(1, -2)
  end

  if len == 1 then
    env:reset()
    output.confirm = true
    output.output = ''
    return EmptyState
  else
    env.db:renewCandidate(env, output)
    output.input = env.input
    return ChineseState
  end
end

function ChineseState:enter(env, _, output)
  output.output = env.input
  output.confirm = true
  env:reset()
  return EmptyState
end

function ChineseState:page(env, input, output)
  if input and input.isUp and env.candidate_size >= (env.page_offset + env.page_size + 1) or not input then
    env.page_offset = env.page_offset + env.page_size
  elseif input and not input.isUp and env.page_offset > 0 then
    env.page_offset = env.page_offset - env.page_size
  end

  local offset = env.page_offset
  output.input = env.input
  for i = 1, env.page_size do
    -- TODO: use new update candidate function?
    output.display[i] = (offset + i) <= env.candidate_size and env.candidate[offset + i] or nil
  end
  return ChineseState
end

---
--- Temp Engligh Mode (Or Command Mode?)
---

TmpEnState.config = {
  ['/'] = { 'punc' }, [' '] = { 'punc' }, ['\n'] = { 'toEmpty' }, [':'] = { 'toCmd' }, ['\027'] = { 'toEmpty' }
}

TmpEnState.toCmd = normal

function TmpEnState:toEmpty(_, _, output)
  output.confirm = true
  return EmptyState
end

function TmpEnState:punc(env, input, output)
  EmptyState:punc(env, input, output)
  return EmptyState
end

---
--- Output
---

---@class Output
---@field input string?: what codes user input. See usage below.
---@field output string?: nil for origin input and '' for empty output, when confirm is true the output is written on the screen
---@field confirm boolean: whether the output should be written.
---@field display string[]: items to be displayed, include items to be selected and input chars.
---
---confirm = true and output = nil means the origin input will be written
---confirm = true and input = nil means the IMInserted should be triggered
local Output = {}

function Output.new()
  return setmetatable({
    input = nil,
    output = '',
    confirm = false,
    display = {},
  }, { __index = Output })
end

function Output:reset()
  self.input = nil
  self.output = ''
  self.confirm = false
  for k in pairs(self.display) do self.display[k] = nil end
end

---
--- Interface
---

local function im_generator(db, user_config)
  local fsm = EmptyState
  -- @param page_offset: work with display and candidate, which range of
  --                    candidate items will be displayed.
  -- @param candidate: all output items.
  local env = {
    db = db,
    -- TODO: buffer and offset
    config = user_config,
    number_prefix = false,
    punc_state = {},

    input = '',
    page_offset = 0,
    page_size = 5,
    candidate_size = 0,
    -- TODO: replace table with iter
    candidate = {},

    reset = function(self)
      self.number_prefix = false
      self.input = ''
      self.page_offset = 0
      self.candidate_size = 0
      for k in pairs(self.candidate) do self.candidate[k] = nil end
    end,
  }

  return function(input)
    local output = Output.new()
    local func = fsm.config[input] or {}
    local f = func[1] and fsm[func[1]] or normal
    fsm = f(fsm, env, func.params or input, output)
    return output
  end
end

---
--- 3. 插件主体
---

local db
local config = {
  db_path = vim.fn.stdpath('config') .. 'sime.txt',
  db_mode = 'r',
  im_name = "yu", -- table name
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
local Sime = {}

local convert = {
  ['<ESC>'] = '\027', ['<CR>'] = '\n', ['<SPACE>'] = ' ', ['<TAB>'] = '\t', ['<BS>'] = '\b',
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

    for k, _ in pairs(popup_bar) do popup_bar[k] = nil end
    local i = 1
    popup_bar[i] = { string.format("%-4s", output.input or ''), "PmenuSel" }
    for _, v in ipairs(output.display) do
      i = i + 1
      popup_bar[i] = { ' ' .. tostring(i - 1) .. ' ' .. v, "Pmenu" }
    end

    -- Get cursor position
    local current_row = vim.api.nvim_win_get_cursor(0)[1] - 1
    -- popup_opts.virt_lines_above = current_row ~= 0
    vim.api.nvim_buf_set_extmark(0, vim.b.ns_id, current_row, 0, popup_opts)

    if output.confirm then
      if not output.input then
        vim.cmd [[doautocmd User IMInserted]]
      end
      return output.output or input
    end
  end
end

---
--- Plugin Setup(TODO: lazy load)
---

local function bufSetup(user_config)
  vim.b.ns_id = vim.api.nvim_create_namespace("im" .. tonumber(vim.api.nvim_get_current_buf()))
  vim.b.keymap_name = user_config.im_name
  vim.b.im = im_generator(db, user_config)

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

function Sime.setup(user_config)
  config = vim.tbl_deep_extend('force', config, user_config)
  db = Dict.new(config.db_path, config.db_mode)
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
    vim.api.nvim_buf_clear_namespace(0, vim.b.ns_id, 0, -1)
  end,
})
vim.api.nvim_create_autocmd({ 'BufWinEnter' }, {
  pattern = "*",
  callback = function()
    bufSetup(config)
  end,
})

return Sime
-- vim: set tw=75 ts=2 sw=2 nu nuw=4 list lcs=eol\:$:
