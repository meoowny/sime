#!/usr/bin/env -S nvim -ll
--- Example Usage: require"nvim-sime".setup{ db_path = "db", db_mode="r" }
local bit = require "bit" -- used for signed 32 bit numbers

--- Arrays ------------------------------------------------------ {{{1
--- Farray ------------------------------------------------------ {{{2

---@class Farray
---@field private file file*
local Farray = { type = "Farray" }

--- Bytecode Handler -------------------------------------------- {{{3

function Farray.parseInt(str)
  if not str or #str < 4 then return end
  local b1, b2, b3, b4 = str:byte(1, 4)
  return bit.lshift(b1, 24) + bit.lshift(b2, 16) + bit.lshift(b3, 8) + b4
end

function Farray.dumpInt(num)
  local b1 = bit.band(bit.rshift(num, 24), 0xff)
  local b2 = bit.band(bit.rshift(num, 16), 0xff)
  local b3 = bit.band(bit.rshift(num, 8), 0xff)
  local b4 = bit.band(bit.rshift(num, 0), 0xff)
  return string.char(b1, b2, b3, b4)
end

function Farray.parseBytes(str)
  local result = {}
  for byte in str:gmatch("....") do
    table.insert(result, Farray.parseInt(byte))
  end
  return result
end

--- Loader ------------------------------------------------------ {{{3

function Farray.open(filename, _)
  local file = io.open(filename, "rb")
  local is_empty = file == nil or file:read(8) == nil
  local arr = { file = not is_empty and file or io.tmpfile(), is_empty = is_empty }
  return setmetatable(arr, {
    __index = function(self, key)
      if type(key) ~= "number" then return Farray[key] end
      self.file:seek("set", key * 4)
      -- when beyond eof, set to default as 0
      return Farray.parseInt(self.file:read(4)) or 0
    end,
    __newindex = function() end,
  })
end

function Farray:close()
  self.file:close()
end

---@param filename string
---@param arr integer[]
---@return Farray?
function Farray.dump(filename, arr)
  local file = io.open(filename, "wb")
  if file == nil then return end

  file:seek("set", 4)
  for i = 1, table.maxn(arr) do
    file:write(Farray.dumpInt(arr[i] or 0))
  end
  file:close()

  return Farray.open(filename)
end

---@return integer[]
function Farray:toArray()
  self.file:seek("set", 4)
  return Farray.parseBytes(self.file:read("*a"))
end

--- Marray ------------------------------------------------------ {{{2

---@class Marray
---@field private trie integer[]
local Marray = { type = "Marray", close = function() end }

---@param filename string
---@param default integer[]
---@return Marray
function Marray.open(filename, default)
  local trie = Farray.open(filename)
  local arr = { trie = trie.is_empty and default or trie:toArray() }
  local _ = trie.is_empty or trie:close()
  return setmetatable(arr, {
    __index = setmetatable(arr.trie, { __index = Marray }),
    __newindex = arr.trie,
  })
end

function Marray:toArray()
  return self.trie
end

--- Warray ------------------------------------------------------ {{{2

---@class Warray
---@field private buf string
local Warray = { type = "Warray", close = function() end }

function Warray.open(filename, _)
  local file = io.open(filename, "rb")
  local arr = { buf = file and file:seek("set", 4) and file:read("*a") or "" }
  local _ = file and file:close()
  return setmetatable(arr, {
    __index = function(self, key)
      if type(key) ~= "number" then return Warray[key] end
      local tail = 4 * key
      return Farray.parseInt(self.buf:sub(tail - 3, tail))
    end,
    __newindex = function() end,
  })
end

function Warray:toArray()
  return Farray.parseBytes(self.buf)
end

--- Datrie ------------------------------------------------------ {{{1

---@class Datrie
---@field private base Farray|Marray|Warray
---@field private check Farray|Marray|Warray
local Datrie = { INITIAL_STATE = 1, ROOT_CHECK = -2 }

---@class Iterator
---@field private trie Datrie
---@field private stack integer[]
---@field private root_state integer
local Iterator = {}

---@param db_path string?
---@param mode? "f"|"r"|"w": default as 'f'
---@return Datrie
function Datrie.new(db_path, mode)
  local Array = mode == "w" and Marray or mode == "r" and Warray or Farray
  local base = Array.open((db_path or "") .. "/trie.base", { 1 })
  local check = Array.open((db_path or "") .. "/trie.check", { Datrie.ROOT_CHECK })
  return setmetatable({ base = base, check = check }, { __index = Datrie })
end

function Datrie:close()
  self.base:close()
  self.check:close()
end

local counter = 0
function Datrie:dump(path)
  -- BUG: unused __len
  print(#self.base, self.base.type)
  print(counter)
  Farray.dump((path or "") .. "/trie.base", self.base:toArray()):close()
  Farray.dump((path or "") .. "/trie.check", self.check:toArray()):close()
end

--- Utils ------------------------------------------------------- {{{2

function Datrie:isSpare(state)
  return (self.base[state] == nil or self.base[state] == 0)
      and (self.check[state] == nil or self.check[state] == 0)
end

function Datrie:isLeaf(state)
  return self.base[state] and self.base[state] < 0
end

function Datrie:isRoot(state)
  return self.check[state] == Datrie.ROOT_CHECK
end

function Datrie:markLeaf(state)
  if self.base[state] and self.base[state] > 0 then
    self.base[state] = -self.base[state]
  end
end

---@param state integer
---@param byte integer
---@return integer?
function Datrie:step(state, byte)
  local next_state = math.abs(self.base[state]) + byte
  return self.check[next_state] == state and next_state or nil
end

--- Build ------------------------------------------------------- {{{2

function Datrie:insert(init_state, bytes)
  local state = init_state
  for _, byte in ipairs(bytes) do
    state = self:insertByte(state, byte)
  end
  return state
end

function Datrie:insertByte(state, byte)
  local next_base = math.abs(self.base[state])
  local next_state = next_base + byte

  if self.check[next_state] == state then
    return next_state
  elseif not self:isSpare(next_state) then
    local conflict_state = self.check[next_state]
    local child_bytes, conflict_child_bytes = self:getChildBytes(state), self:getChildBytes(conflict_state)

    if self.check[state] ~= conflict_state and #conflict_child_bytes < #child_bytes then
      local new_base = self:findAvailableBase(conflict_state, conflict_child_bytes)
      self:rebase(conflict_state, new_base, conflict_child_bytes)
    else
      next_base = self:findAvailableBase(state, child_bytes, byte)
      self:rebase(state, next_base, child_bytes)
      next_state = next_base + byte
    end
  end
  self.check[next_state] = state
  self.base[next_state] = next_base

  return next_state
end

function Datrie:findAvailableBase(state, child_bytes, byte)
  local new_base = math.abs(self.base[state]) + 1
  while byte and not self:isSpare(new_base + byte) or not self:isUsable(child_bytes, new_base) do
    new_base = new_base + 1
  end
  return new_base
end

function Datrie:isUsable(child_bytes, new_base)
  for _, byte in ipairs(child_bytes) do
    if not self:isSpare(new_base + byte) then
      return false
    end
  end
  return true
end

function Datrie:rebase(state, new_base, child_bytes)
  local old_base = math.abs(self.base[state])
  for _, byte in ipairs(child_bytes) do
    local old_state, new_state = old_base + byte, new_base + byte
    self:migrate(old_state, new_state, state)
  end
  local is_leaf = self:isLeaf(state)
  self.base[state] = new_base
  if is_leaf then
    self:markLeaf(state)
  end
end

function Datrie:migrate(old_state, new_state, parent_state)
  counter = counter + 1
  local old_base = self.base[old_state]
  self.base[new_state] = old_base
  self.check[new_state] = parent_state

  old_base = math.abs(old_base)
  for _, byte in ipairs(self:getChildBytes(old_state)) do
    self.check[old_base + byte] = new_state
  end
  self.base[old_state] = nil
  self.check[old_state] = nil
end

function Datrie:push(key, value)
  local state = self:insert(self.INITIAL_STATE, { (key .. ' '):byte(1, -1) })
  state = self:insertByte(state, #self:getChildBytes(state))
  state = self:insert(state, { (' ' .. value):byte(1, -1) })
  self:markLeaf(state)
  return state
end

--- Query ------------------------------------------------------- {{{2

function Datrie:walk(prefix)
  if prefix == nil then return end
  ---@type integer?
  local state = self.INITIAL_STATE
  for _, byte in ipairs { prefix:byte(1, -1) } do
    if state == nil then break end
    state = self:step(state, byte)
  end
  return state
end

function Datrie:rangeQuery(prefix)
  local state = self:walk(prefix)
  return Iterator.new(self, state)
end

--- Getter ------------------------------------------------------ {{{2

function Datrie:getChildBytes(state)
  local result = {}
  if self:isSpare(state) then return result end
  local base = math.abs(self.base[state])
  for child_state = base + 256, base, -1 do
    if self.check[child_state] == state then
      local byte = child_state - base
      table.insert(result, byte)
    end
  end
  return result
end

function Datrie:getByte(state)
  if self:isSpare(state) then return end
  local base = math.abs(self.base[self.check[state]])
  return state - base
end

function Datrie:getValue(state, delimiter)
  local d = delimiter and string.byte(delimiter)
  local result = {}
  while not self:isRoot(state) do
    local byte = self:getByte(state)
    if byte == nil or d and byte == d then break end
    table.insert(result, 1, byte)
    state = self.check[state]
  end
  return result
end

--- Iterator ---------------------------------------------------- {{{1

function Iterator.new(trie, root_state)
  return setmetatable({ trie = trie, stack = { root_state }, root_state = root_state }, { __index = Iterator })
end

function Iterator:step(byte)
  local state = table.remove(self.stack)
  if state == nil then return self end
  local next_state = self.trie:step(state, byte)
  table.insert(self.stack, next_state)
  return self
end

function Iterator:move(byte)
  self:step(byte)
  self.root_state = self.stack[#self.stack]
  return self
end

function Iterator:next()
  while true do
    local state = table.remove(self.stack)
    if state == nil then return end
    for byte = 256, 0, -1 do
      ---@type integer?
      local next_state = self.trie:step(state, byte)
      table.insert(self.stack, next_state)
    end

    local current_state = self:peek()
    if current_state == nil or self.trie:isLeaf(current_state) then
      return current_state
    end
  end
end

function Iterator:skip(n)
  for _ = 1, n do
    self:next()
  end
  return self
end

function Iterator:peek()
  return self.stack[#self.stack]
end

function Iterator:isConsumed()
  return #self.stack == 0
end

function Iterator:reset()
  self.stack = { self.root_state }
  return self
end

function Iterator:clear()
  self.root_state = nil
  return self:reset()
end

--- 1. Dict Loader ---------------------------------------------- {{{1

---@class Dict
---@field private db Datrie
local Dict = {}

function Dict:renewCandidate(context, output)
  local iter = self.db:rangeQuery(context.input)
  if iter == nil then return end
  context.candidate = iter
  context:loadCandidate(output)
end

function Dict:refineCandidate(context, output, byte)
  context.candidate:reset():move(byte)
  context:loadCandidate(output)
end

function Dict:endIter()
  return self.db:rangeQuery()
end

function Dict:getValue(state, delimiter)
  return self.db:getValue(state, delimiter)
end

---@param dict_path string
---@param db_mode "f"|"r"|"w"
---@return Dict
function Dict.new(dict_path, db_mode)
  local trie = Datrie.new(dict_path, db_mode)
  assert(trie, "Lookup table open failed.")
  return setmetatable({ db = trie }, { __index = Dict })
end

--- 2. Simple FSM Implements ------------------------------------ {{{1

local State = { config = {} }
State.__index = State

function State:process(context, input, output)
  local func = self.config[input] or {}
  local f = func[1] and self[func[1]] or self.normalProcess
  return f(self, context, func.params or input, output)
end

local EmptyState = setmetatable({}, State)
local ChineseState = setmetatable({}, State)
local MacroState = setmetatable({}, State)
local NumberState = setmetatable({}, State)

-- For output the original input chars
function State:normalProcess(context, _, output)
  output.output = nil
  output.confirm = true
  context:reset()
  return self
end

function State:clear(context, _, output)
  output.confirm = true
  context:reset()
  return EmptyState
end


--- Empty State ------------------------------------------------- {{{2

EmptyState.config = {
  ['0'] = { 'number' }, ['1'] = { 'number' }, ['2'] = { 'number' }, ['3'] = { 'number' }, ['4'] = { 'number' },
  ['5'] = { 'number' }, ['6'] = { 'number' }, ['7'] = { 'number' }, ['8'] = { 'number' }, ['9'] = { 'number' },
  a = { 'letter' }, b = { 'letter' }, c = { 'letter' }, d = { 'letter' }, e = { 'letter' }, f = { 'letter' }, g = { 'letter' },
  h = { 'letter' }, i = { 'letter' }, j = { 'letter' }, k = { 'letter' }, l = { 'letter' }, m = { 'letter' }, n = { 'letter' },
  o = { 'letter' }, p = { 'letter' }, q = { 'letter' }, r = { 'letter' }, s = { 'letter' }, t = { 'letter' },
  u = { 'letter' }, v = { 'letter' }, w = { 'letter' }, x = { 'letter' }, y = { 'letter' }, z = { 'letter' },
  [','] = { 'punct' }, ['.'] = { 'punct' }, ['/'] = { 'toMacro' }, [';'] = { 'punct' }, ['\''] = { 'punct' },
  ['<'] = { 'punct' }, ['>'] = { 'punct' }, ['?'] = { 'punct' }, [':'] = { 'punct' }, ['\"'] = { 'punct' },
  ['['] = { 'punct' }, [']'] = { 'punct' }, ['\\'] = { 'punct' }, ['-'] = { 'punct' }, ['='] = { 'punct' },
  ['{'] = { 'punct' }, ['}'] = { 'punct' }, ['|'] = { 'punct' }, ['_'] = { 'punct' }, ['+'] = { 'punct' },
  ['!'] = { 'punct' }, ['@'] = { 'punct' }, ['#'] = { 'punct' }, ['$'] = { 'punct' }, ['%'] = { 'punct' }, ['^'] = { 'punct' },
  ['&'] = { 'punct' }, ['*'] = { 'punct' }, ['('] = { 'punct' }, [')'] = { 'punct' }, ['`'] = { 'punct' }, ['~'] = { 'punct' },
}

function EmptyState:letter(context, input, output)
  return ChineseState:letter(context, input, output)
end

function EmptyState:number(context, input, output)
  return NumberState:number(context, input, output)
end

function EmptyState:punct(context, input, output)
  local punct = context.punct
  output.confirm = true

  if type(punct[input]) == 'table' then
    local state = context.punc_state[input] or 1
    context.punc_state[input] = state % #punct[input] + 1
    output.output = output.output .. punct[input][state]
  else
    output.output = output.output .. punct[input]
  end
  return EmptyState
end

function EmptyState:toMacro(context, _, output)
  output.confirm = true
  return MacroState
end

--- Chinese State ----------------------------------------------- {{{2

ChineseState.config = vim.tbl_deep_extend("force", EmptyState.config, {
  ['1'] = { 'select', params = { id = 1 } }, ['2'] = { 'select', params = { id = 2 } }, ['3'] = { 'select', params = { id = 3 } },
  ['4'] = { 'select', params = { id = 4 } }, ['5'] = { 'select', params = { id = 5 } }, ['6'] = { 'select', params = { id = 6 } },
  ['7'] = { 'select', params = { id = 7 } }, ['8'] = { 'select', params = { id = 8 } }, ['9'] = { 'select', params = { id = 9 } },
  [' '] = { 'select', params = { id = 1 } }, [';'] = { 'select', params = { id = 2 } },
  ['\''] = { 'select', params = { id = 3 } }, ['\t'] = { 'select', params = { id = 4 } },
  ['['] = { 'page', params = { isUp = false } }, [']'] = { 'page', params = { isUp = true } },
  -- [','] = {'page', params = {isUp = false}}, ['.'] = {'page', params = {isUp = true}},
  ['\n'] = { 'enter' }, ['\027'] = { 'clear' }, ['\b'] = { 'backspace' }, ['/'] = { 'punct' },
  -- ['+'] = {'add'}, ['-'] = {'delete'},
  A = { 'caps' }, B = { 'caps' }, C = { 'caps' }, D = { 'caps' }, E = { 'caps' }, F = { 'caps' }, G = { 'caps' },
  H = { 'caps' }, I = { 'caps' }, J = { 'caps' }, K = { 'caps' }, L = { 'caps' }, M = { 'caps' }, N = { 'caps' },
  O = { 'caps' }, P = { 'caps' }, Q = { 'caps' }, R = { 'caps' }, S = { 'caps' }, T = { 'caps' },
  U = { 'caps' }, V = { 'caps' }, W = { 'caps' }, X = { 'caps' }, Y = { 'caps' }, Z = { 'caps' },
})

function ChineseState:letter(context, input, output)
  if #context.input >= 4 then
    self:select(context, input, output)
  end

  local is_new_input = context.input == ''
  context.page_offset = 0
  context.input = context.input .. input

  output.input = context.input
  if is_new_input then
    context.db:renewCandidate(context, output)
  else
    context.db:refineCandidate(context, output, input:byte(1))
  end
  return ChineseState
end

function ChineseState:caps(context, input, output)
  self:select(context, input, output)
  output.output = output.output .. ' ' .. input
  return EmptyState
end

function ChineseState:punct(context, input, output)
  self:select(context, input, output)
  return EmptyState:punct(context, input, output)
end

function ChineseState:select(context, input, output)
  local index = (input and input.id or 1)
  local selected_char = context.display[index] or ''
  context:reset()
  output:reset()

  output.confirm = true
  output.output = selected_char
  return EmptyState
end

function ChineseState:backspace(context, input, output)
  if #context.input <= 1 then
    output.output = ''
    return self:clear(context, input, output)
  else
    context.input = context.input:sub(1, -2)
    context.page_offset = 0
    context.db:renewCandidate(context, output)
    output.input = context.input
    return ChineseState
  end
end

function ChineseState:enter(context, input, output)
  output.output = context.input
  return self:clear(context, input, output)
end

function ChineseState:page(context, input, output)
  if (not input or input.isUp) and not context.candidate:isConsumed() then
    context.page_offset = context.page_offset + context.page_size
  else
    if input and not input.isUp and context.page_offset > 0 then
      context.page_offset = context.page_offset - context.page_size
    end
    context.candidate:reset():skip(context.page_offset)
  end

  output.input = context.input
  context:loadCandidate(output)
  return ChineseState
end

--- Macro State ------------------------------------------------- {{{2

MacroState.config = {
  ['/'] = { 'punct' }, [' '] = { 'punct' }, ['\n'] = { 'toEmpty' }, [':'] = { 'toCmd' }, ['\027'] = { 'toEmpty' }
}

MacroState.toCmd = State.normalProcess
MacroState.punct = EmptyState.punct

function MacroState:toEmpty(_, _, output)
  output.confirm = true
  return EmptyState
end

--- Number State ------------------------------------------------ {{{2

NumberState.config = {
  ['0'] = { 'number' }, ['1'] = { 'number' }, ['2'] = { 'number' }, ['3'] = { 'number' }, ['4'] = { 'number' },
  ['5'] = { 'number' }, ['6'] = { 'number' }, ['7'] = { 'number' }, ['8'] = { 'number' }, ['9'] = { 'number' },
  ['.'] = { 'number' }, [':'] = { 'number' },
  ['\n'] = { 'confirm' }, [' '] = { 'confirm' },
  ['\027'] = { 'clear' },
}

function NumberState:number(context, input, output)
  context.input = context.input .. input
  output.input = context.input
  return NumberState
end

function NumberState:confirm(context, input, output)
  output.output = context.input
  return self:clear(context, input, output)
end

function NumberState:normalProcess(context, input, output)
  self:confirm(context, input, output)
  return EmptyState:process(context, input, output)
end

--- Context & Output -------------------------------------------- {{{1

---@class Context
---@field db Dict
---@field punct table<string, string>
---@field punc_state table<string, integer>
---@field input string
---@field page_offset integer: work with display and candidate, which range of candidate items will be displayed
---@field page_size integer
---@field candidate Iterator: all output items
---@field display string[]
local Context = {}

function Context.new(user_punct, db)
  local punct = {  -- punct should include as much as keys
    [' '] = ' ', ['\t'] = '\t', ['`'] = '`', ['~'] = '·',
    ['.'] = '。', [','] = '，', ['/'] = '/', [';'] = '；', ['\''] = { '‘', '’' },
    ['<'] = '《', ['>'] = '》', ['?'] = '？', [':'] = '：', ['\"'] = { '“', '”' },
    ['['] = '【', [']'] = '】', ['\\'] = '、', ['-'] = '-', ['='] = '=',
    ['{'] = '〖', ['}'] = '〗', ['|'] = '|', ['_'] = '——', ['+'] = '+',
    ['!'] = '！', ['@'] = '@', ['#'] = '#', ['$'] = '￥', ['%'] = '%',
    ['^'] = '……', ['&'] = '&', ['*'] = '*', ['('] = '（', [')'] = '）',
  }
  for k, v in pairs(punct) do
    punct[k] = user_punct and user_punct[k] or v
  end
  return setmetatable({
    db = db,
    punct = punct,
    punc_state = {},

    input = '',
    page_offset = 0,
    page_size = 5,
    candidate = db:endIter(),
    display = {},
  }, { __index = Context })
end

function Context:loadCandidate(output)
  self.display = {}
  for i = 1, self.page_size do
    local state = self.candidate:next()
    if state == nil then break end
    local char = string.char(unpack(self.db:getValue(state, ' ')))
    output.display[i] = char
    self.display[i] = char
  end
end

function Context:reset()
  self.input, self.page_offset = '', 0
  self.candidate:clear()
  self.display = {}
end

---@class Output
---@field input string?: what codes user input. See usage below.
---@field output string?: nil for origin input and '' for empty output, when confirm is true the output is written on the screen
---@field confirm boolean: whether the output should be written.
---@field display string[]: items to be displayed, include items to be selected and input chars.
---
---confirm = true and output = nil means the origin input will be written
---confirm = true and input = nil means that the candidates should be removed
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
  self.input, self.output, self.confirm = nil, '', false
  for k in pairs(self.display) do self.display[k] = nil end
end

--- Interface --------------------------------------------------- {{{1

---@param db Dict
---@param user_config table?
---@return fun(input: string):Output
local function imGenerator(db, user_config)
  local fsm = EmptyState
  local context = Context.new(user_config, db)

  return function(input)
    local output = Output.new()
    fsm = fsm:process(context, input, output)
    return output
  end
end

--- }}}

if arg[1] or not vim.fn then
  if #arg >= 3 and ("dump"):match(arg[1]) then
    local trie = Datrie.new(nil, "w")
    for line in io.lines(arg[2]) do
      local pair = vim.split(line, ' ')
      trie:push(pair[1], pair[2])
    end
    trie:dump(arg[3])
  elseif arg[2] and ("translate"):match(arg[1]) then
    local db = Dict.new(arg[3] or "db", "r")
    local im = imGenerator(db)
    local result, output = "", { display = {} }
    for ch in arg[2]:gmatch(".") do
      output = im(ch)
      if output.confirm then
        result = result .. (output.output or ch)
      end
    end

    if #output.display == 0 then print(result) end
    for _, v in ipairs(output.display) do
      print(result .. v)
    end
  end
  return
end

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
    local output = im(ch)

    if output.input then
      buf_config.width = #output.input
      local lines = vim.iter(output.display):enumerate():map(function (i, v)
        local cand = i .. '. ' .. v
        buf_config.width = math.max(buf_config.width, #cand)
        return cand
      end):totable()

      local mode = vim.fn.mode()
      if mode ~= "c" and mode ~= "n" then
        if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
          M.buf_id = vim.api.nvim_create_buf(false, true)
        end
        vim.schedule(function()
          vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
          buf_config.title = output.input
          buf_config.height = math.max(#lines, 1)
          if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
            M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
          else
            vim.api.nvim_win_set_config(M.win_id, buf_config)
          end
        end)
      else
        -- print(("%-4s| %s"):format(output.input, table.concat(lines, ' ')))
        vim.schedule(function()
          vim.notify_once(("%-4s| %s"):format(output.input, table.concat(lines, ' ')))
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
  local db = Dict.new(config.db_path, config.db_mode)
  local im = imGenerator(db, config.punct)
  local convert = { ['<ESC>'] = '\027', ['<CR>'] = '\n', ['<SPACE>'] = ' ', ['<TAB>'] = '\t', ['<BS>'] = '\b', ['<C-H>'] = '\b' }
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

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
