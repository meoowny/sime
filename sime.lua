#!/usr/bin/env -S nvim -ll
local bit = require "bit" -- used for signed 32 bit numbers

--- Arrays ------------------------------------------------------ {{{1
--- Bytecode Handler -------------------------------------------- {{{2

local NoopOperator = function() end

local Bytes = {}

---@param str string
---@return integer?
function Bytes.parseInt(str)
  if not str or #str < 4 then return end
  local b1, b2, b3, b4 = str:byte(1, 4)
  return bit.lshift(b1, 24) + bit.lshift(b2, 16) + bit.lshift(b3, 8) + b4
end

function Bytes.dumpInt(num)
  local b1 = bit.band(bit.rshift(num, 24), 0xff)
  local b2 = bit.band(bit.rshift(num, 16), 0xff)
  local b3 = bit.band(bit.rshift(num, 8), 0xff)
  local b4 = bit.band(bit.rshift(num, 0), 0xff)
  return string.char(b1, b2, b3, b4)
end

function Bytes.parseBytes(str)
  local result = {}
  for byte in str:gmatch("....") do
    table.insert(result, Bytes.parseInt(byte))
  end
  return result
end

---@param filename string
---@param arr integer[]
function Bytes.dump(filename, arr)
  local file = io.open(filename, "wb")
  if file == nil then return end

  file:seek("set", 4)
  for i = 1, table.maxn(arr) do
    file:write(Bytes.dumpInt(arr[i] or 0))
  end
  file:close()
end

--- Farray ------------------------------------------------------ {{{2

---@class Farray
---@field private file file*
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
local Farray = { type = "Farray", set = NoopOperator }

function Farray.open(filename, _)
  local file = io.open(filename, "rb")
  local is_empty = file == nil or file:read(8) == nil
  local arr = { file = not is_empty and file or io.tmpfile(), is_empty = is_empty }
  return setmetatable(arr, { __index = Farray })
end

function Farray:close()
  self.file:close()
end

function Farray:get(key)
  self.file:seek("set", key * 4)
  -- when beyond eof, set to default as 0
  return Bytes.parseInt(self.file:read(4)) or 0
end

---@return integer[]
function Farray:toArray()
  self.file:seek("set", 4)
  return Bytes.parseBytes(self.file:read("*a"))
end

--- Marray ------------------------------------------------------ {{{2

---@class Marray
---@field private trie integer[]
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
local Marray = { type = "Marray", close = NoopOperator }

---@param filename string
---@param default integer[]
---@return Marray
function Marray.open(filename, default)
  local trie = Farray.open(filename)
  local arr = { trie = trie.is_empty and default or trie:toArray() }
  local _ = trie.is_empty or trie:close()
  return setmetatable(arr, { __index = Marray })
end

function Marray:get(key)
  return self.trie[key]
end

function Marray:set(key, value)
  self.trie[key] = value
end

function Marray:toArray()
  return self.trie
end

--- Warray ------------------------------------------------------ {{{2

---@class Warray
---@field private buf string
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
local Warray = { type = "Warray", close = NoopOperator, set = NoopOperator }

function Warray.open(filename, _)
  local file = io.open(filename, "rb")
  local arr = { buf = file and file:seek("set", 4) and file:read("*a") or "" }
  local _ = file and file:close()
  return setmetatable(arr, { __index = Warray })
end

function Warray:get(key)
  local tail = 4 * key
  return Bytes.parseInt(self.buf:sub(tail - 3, tail)) or 0
end

function Warray:toArray()
  return Bytes.parseBytes(self.buf)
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
  Bytes.dump((path or "") .. "/trie.base", self.base:toArray())
  Bytes.dump((path or "") .. "/trie.check", self.check:toArray())
end

--- Utils ------------------------------------------------------- {{{2

function Datrie:isSpare(state)
  return (self.base:get(state) == nil or self.base:get(state) == 0)
      and (self.check:get(state) == nil or self.check:get(state) == 0)
end

function Datrie:isLeaf(state)
  return self.base:get(state) and self.base:get(state) < 0
end

function Datrie:isRoot(state)
  return self.check:get(state) == Datrie.ROOT_CHECK
end

function Datrie:markLeaf(state)
  if self.base:get(state) and self.base:get(state) > 0 then
    self.base:set(state, -self.base:get(state))
  end
end

---@param state integer
---@param byte integer
---@return integer?
function Datrie:step(state, byte)
  local next_state = math.abs(self.base:get(state)) + byte
  return self.check:get(next_state) == state and next_state or nil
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
  local next_base = math.abs(self.base:get(state))
  local next_state = next_base + byte

  if self.check:get(next_state) == state then
    return next_state
  elseif not self:isSpare(next_state) then
    local conflict_state = self.check:get(next_state)
    local child_bytes, conflict_child_bytes = self:getChildBytes(state), self:getChildBytes(conflict_state)

    if self.check:get(state) ~= conflict_state and #conflict_child_bytes < #child_bytes then
      local new_base = self:findAvailableBase(conflict_state, conflict_child_bytes)
      self:rebase(conflict_state, new_base, conflict_child_bytes)
    else
      next_base = self:findAvailableBase(state, child_bytes, byte)
      self:rebase(state, next_base, child_bytes)
      next_state = next_base + byte
    end
  end
  self.check:set(next_state, state)
  self.base:set(next_state, next_base)

  return next_state
end

function Datrie:findAvailableBase(state, child_bytes, byte)
  local new_base = math.abs(self.base:get(state)) + 1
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
  local old_base = math.abs(self.base:get(state))
  for _, byte in ipairs(child_bytes) do
    local old_state, new_state = old_base + byte, new_base + byte
    self:migrate(old_state, new_state, state)
  end
  local is_leaf = self:isLeaf(state)
  self.base:set(state, new_base)
  if is_leaf then
    self:markLeaf(state)
  end
end

function Datrie:migrate(old_state, new_state, parent_state)
  counter = counter + 1
  local old_base = self.base:get(old_state)
  self.base:set(new_state, old_base)
  self.check:set(new_state, parent_state)

  old_base = math.abs(old_base)
  for _, byte in ipairs(self:getChildBytes(old_state)) do
    self.check:set(old_base + byte, new_state)
  end
  self.base:set(old_state, nil)
  self.check:set(old_state, nil)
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
  local base = math.abs(self.base:get(state))
  for child_state = base + 256, base, -1 do
    if self.check:get(child_state) == state then
      local byte = child_state - base
      table.insert(result, byte)
    end
  end
  return result
end

function Datrie:getByte(state)
  if self:isSpare(state) then return end
  local base = math.abs(self.base:get(self.check:get(state)))
  return state - base
end

function Datrie:getValue(state, delimiter)
  local d = delimiter and string.byte(delimiter)
  local result = {}
  while not self:isRoot(state) do
    local byte = self:getByte(state)
    if byte == nil or d and byte == d then break end
    table.insert(result, 1, byte)
    state = self.check:get(state)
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

---@class State
local State = { get_processor = function(_, _) return nil end }
State.__index = State

function State:process(context, input, output)
  local func = self:get_processor(input) or {}
  local f = func[1] and self[func[1]] or self.normalProcess
  return f(self, context, func.params or input, output)
end

---@class EmptyState: State
local EmptyState = setmetatable({}, State)
---@class ChineseState: State
local ChineseState = setmetatable({}, State)
---@class MacroState: State
local MacroState = setmetatable({}, State)
---@class NumberState: State
local NumberState = setmetatable({}, State)
---@class EnglishState: State
local EnglishState = setmetatable({}, State)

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

function EmptyState:get_processor(input)
  if input >= '0' and input <= '9' then return { 'number' }
  elseif input >= 'a' and input <= 'z' then return { 'letter' }
  elseif input >= 'A' and input <= 'Z' then return { 'letter' }
  elseif input == '/' then return { 'toMacro' }
  elseif input >= '!' and input <= '~' then return { 'punct' }
  end
end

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

function EmptyState:toMacro(_, _, output)
  output.confirm = true
  return MacroState
end

--- Chinese State ----------------------------------------------- {{{2

function ChineseState:get_processor(input)
  if input >= '0' and input <= '9' then return { 'select', params = { id = input - '0' } }
  elseif input == ' ' then return { 'select', params = { id = 1 } }
  elseif input == ';' then return { 'select', params = { id = 2 } }
  elseif input == '\'' then return { 'select', params = { id = 3 } }
  elseif input == '\t' then return { 'select', params = { id = 4 } }
  elseif input == '[' then return { 'page', params = { isUp = false } }
  elseif input == ']' then return { 'page', params = { isUp = true } }
  elseif input == '\n' then return { 'enter' }
  elseif input == '\027' then return { 'clear' }
  elseif input == '\b' then return { 'backspace' }
  elseif input >= 'a' and input <= 'z' then return { 'letter' }
  elseif input >= 'A' and input <= 'Z' then return { 'caps' }
  elseif input >= '!' and input <= '~' then return { 'punct' }
  elseif input == '\02' then return { 'navigate', params = { isForward = false } }
  elseif input == '\06' then return { 'navigate', params = { isForward = true } }
  end
end

function ChineseState:navigate(context, input, output)
  -- TODO: 可能需要重写
  output.input = context.input
  for i = 1, context.page_size do
    output.display[i] = context.display[i]
  end
  local isForward = input.isForward
  -- TODO: 考虑翻页
  if isForward and context.cursor_pos < #context.display then
    context.cursor_pos = context.cursor_pos + 1
  elseif not isForward and context.cursor_pos > 1 then
    context.cursor_pos = context.cursor_pos - 1
  end
  output.cursor_pos = context.cursor_pos
  return ChineseState
end

function ChineseState:letter(context, input, output)
  if #context.input >= 4 then
    self:select(context, input, output)
  end

  local is_new_input = context.input == ''
  context.page_offset = 0
  context.cursor_pos = 1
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
  -- TODO: 可以在无可选项时使键失效
  local selected_char = input and input.id and (context.display[input.id] or '')
                        or context.display[context.cursor_pos] or context.display[#context.display] or ''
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
    context.cursor_pos = 1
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

function MacroState:get_processor(input)
  if input == '/' or input == ' ' then return { 'punct' }
  elseif input == '\n' or input == '\027' then return { 'toEmpty' }
  elseif input == ':' then return { 'toCmd' }
  end
end

MacroState.toCmd = State.normalProcess
MacroState.punct = EmptyState.punct

function MacroState:toEmpty(_, _, output)
  output.confirm = true
  return EmptyState
end

--- Number State ------------------------------------------------ {{{2

function NumberState:get_processor(input)
  if input >= '0' and input <= '9' or input == '.' or input == ':' then return { 'number' }
  elseif input == '\n' or input == ' ' then return { 'confirm' }
  elseif input == '\027' then return { 'clear' }
  end
end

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

--- English State ----------------------------------------------- {{{2

function EnglishState:get_processor(input)
  if input >= '0' and input <= '9' or input >= 'a' and input <= 'z' or input >= 'A' and input <= 'Z' then return { 'letter' }
  elseif input == '\n' or input == ' ' then return { 'select' }
  elseif input == '\027' then return { 'clear' }
  end
end

--- Context & Output -------------------------------------------- {{{1

---@class Context
---@field db Dict
---@field punct table<string, string>
---@field punc_state table<string, integer>
---@field input string
---@field page_offset integer: work with display and candidate, which range of candidate items will be displayed
---@field page_size integer
---@field cursor_pos integer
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
    cursor_pos = 1,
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
  self.input, self.page_offset, self.cursor_pos = '', 0, 1
  self.candidate:clear()
  self.display = {}
end

---@class Output
---@field input string?: what codes user input. See usage below.
---@field output string?: nil for origin input and '' for empty output, when confirm is true the output is written on the screen
---@field confirm boolean: whether the output should be written.
---@field display string[]: items to be displayed, include items to be selected and input chars.
---@field cursor_pos integer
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
    cursor_pos = 1,
  }, { __index = Output })
end

function Output:reset()
  self.input, self.output, self.confirm, self.cursor_pos = nil, '', false, 1
  for k = 1, #self.display do self.display[k] = nil end
end

--- Interface --------------------------------------------------- {{{1

---@class Engine
---@field private context Context
---@field private state State
local Engine = {}

---@param db Dict
---@param user_config table?
---@return Engine
function Engine.new(db, user_config)
  return setmetatable({
    state = EmptyState,
    context = Context.new(user_config, db)
  }, { __index = Engine })
end

---@param input string
---@return Output
function Engine:processKey(input)
  local output = Output.new()
  self.state = self.state:process(self.context, input, output)
  return output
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
    local im = Engine.new(db)
    local result, output = "", { display = {} }
    for ch in arg[2]:gmatch(".") do
      output = im:processKey(ch)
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

return {
  Farray = Farray,
  Marray = Marray,
  Warray = Warray,
  Datrie = Datrie,
  Dict = Dict,
  Engine = Engine,
}
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
