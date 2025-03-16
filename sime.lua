#!/usr/bin/env -S nvim -ll
local bit = require "bit" -- used for signed 32 bit numbers

--- Utils ------------------------------------------------------- {{{1

local Bytes = {}
local Utf8 = {}

--- Miscellaneous ----------------------------------------------- {{{2

---@enum KeyCode
local KeyCode = {
  Left = '\02',
  Right = '\06',
  Up = '\016',
  Down = '\014',
  Esc = '\027',
  Delete = '\b',
  Tab = '\t',
  Cr = '\n',
  Shift = '\015', -- TODO: 无理码
}

local function sortAndUniquifyTable(tbl)
  if type(tbl) ~= "table" then return end
  table.sort(tbl)
  local slow, len = 1, #tbl
  for fast = 2, len do
    if tbl[slow] ~= tbl[fast] then
      tbl[slow + 1] = tbl[fast]
      slow = slow + 1
    end
  end
  for i = slow + 1, len do
    tbl[i] = nil
  end
end

local function hasUncommonChar(word, charset)
  for _, ch in Utf8.readStr(word) do
    if not charset[ch] then return true end
  end
  return false
end

local function postponeUncommonWord(tbl, charset)
  local is_uncommon_word, start = {}, nil
  for i, word in ipairs(tbl) do
    is_uncommon_word[i] = hasUncommonChar(word, charset)
    start = start or is_uncommon_word[i] and i or nil
  end
  if not start then return end
  local len, slow = #tbl, start
  for fast = start + 1, len do
    if not is_uncommon_word[fast] then
      for i = fast - 1, slow, -1 do
        tbl[i], tbl[i+1] = tbl[i+1], tbl[i]
        is_uncommon_word[i], is_uncommon_word[i+1] = is_uncommon_word[i+1], is_uncommon_word[i]
      end
      slow = slow + 1
    end
  end
end

local function asyncIpairsStep(tbl, timer, block, callback)
  local getVar, t, i = ipairs(tbl)
  local function run_step()
    local idx, var = getVar(t, i)
    i = idx
    if i then
      block(i, var)
      timer:start(0, 0, run_step)
    else
      callback()
    end
  end
  return run_step
end

local function simeDebug(...)
  local message = table.concat({...}, '\t')
  local f = io.open("ime.log", "a")
  if f then
    f:write(message, '\n')
    f:close()
  end
end

--- Bytecode Handler -------------------------------------------- {{{2

local NoopOperator = function() end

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

--- UTF-8 Utils ------------------------------------------------- {{{2

function Utf8.charLen(str, start)
  local byte = str:byte(start)
  if byte == nil then return nil
  elseif byte >= 0xf8 then return nil
  elseif byte >= 0xf0 then return 4
  elseif byte >= 0xe0 then return 3
  elseif byte >= 0xc0 then return 2
  elseif byte >= 0x80 then return nil
  else return 1
  end
end

function Utf8.strLen(str, start, tail)
  start = start or 1
  tail = tail or #str
  local i, cnt = start, 0
  while i <= tail do
    local len = Utf8.charLen(str, i)
    if len == nil then break end
    cnt = cnt + 1
    i = i + len
  end
  return cnt
end

function Utf8.readStr(str, start, tail)
  start = start or 1
  tail = tail or #str
  local cur, i = start, 0

  return function()
    if cur > tail then return end
    local len = Utf8.charLen(str, cur)
    if len == nil or cur + len - 1 > tail then return end
    local s = str:sub(cur, cur + len - 1)
    cur = cur + len
    i = i + 1
    return i, s
  end
end

--- LRU Cache --------------------------------------------------- {{{2

---@class LRUNode
---@field key any
---@field value any
---@field prev LRUNode?
---@field next LRUNode?
local LRUNode = {}
LRUNode.__index = LRUNode

function LRUNode.new(key, value)
  return setmetatable({ key = key, value = value }, LRUNode)
end

---@class LRUCache
---@field private file file*
---@field private capacity integer
---@field private size integer
---@field private hashmap table<integer, LRUNode>
---@field private head LRUNode
---@field private tail LRUNode
---@field public ins_counter integer
---@field public page_fault_counter integer
local LRUCache = { page_size = 4096 }
LRUCache.__index = LRUCache

function LRUCache.new(file, capacity)
  assert(capacity > 0, "Capacity must be positive")
  local self = setmetatable({
    file = file,
    capacity = capacity,
    size = 0,
    hashmap = {},
    head = LRUNode.new(nil, nil),
    tail = LRUNode.new(nil, nil),
    ins_counter = 0, page_fault_counter = 0,
  }, LRUCache)

  self.head.next = self.tail
  self.tail.prev = self.head
  return self
end

function LRUCache:_insert_to_head(node)
  node.prev = self.head
  node.next = self.head.next
  self.head.next.prev = node
  self.head.next = node
end

function LRUCache:_move_to_head(node)
  if node.prev == self.head then return end
  self:_remove_node(node)
  self:_insert_to_head(node)
end

function LRUCache:_remove_node(node)
  node.prev.next = node.next
  node.next.prev = node.prev
  node.prev = nil
  node.next = nil
  return node
end

function LRUCache:check(pos)
  local page_id = bit.rshift(pos, 10)
  local anc = pos * 4 % self.page_size + 1
  local node = self.hashmap[page_id]
  self.ins_counter = self.ins_counter + 1
  if node then self:_move_to_head(node)
  else
    self.page_fault_counter = self.page_fault_counter + 1
    self.file:seek("set", page_id * self.page_size)
    local block = self.file:read(self.page_size)
    node = LRUNode.new(page_id, block)
    self.hashmap[page_id] = node
    self:_insert_to_head(node)
    if self.size >= self.capacity then
      local removed = self:_remove_node(self.tail.prev)
      self.hashmap[removed.key] = nil
    else self.size = self.size + 1
    end
  end
  return node.value:sub(anc, anc + 3)
end

--- Arrays ------------------------------------------------------ {{{1
--- Farray ------------------------------------------------------ {{{2

---@class Farray
---@field private file file*
---@field private anchor integer
---@field private length integer?
---@field private cache LRUCache
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
local Farray = { type = "Farray", set = NoopOperator }

function Farray.open(file, _, anchor, length, cache)
  return setmetatable({
    file = file,
    cache = cache,
    anchor = anchor,
    length = length,
  }, { __index = Farray })
end

function Farray:close()
  self.file:close()
end

function Farray:get(key)
  simeDebug("try get:", self.anchor + key, self.cache.page_fault_counter, self.cache.ins_counter, self.cache.page_fault_counter / self.cache.ins_counter, self.cache.size)
  return Bytes.parseInt(self.cache:check(self.anchor + key)) or 0
end

function Farray:len()
  return self.length or self.file:seek('end') / 4
end

function Farray:dump(file)
  self.file:seek("set", (self.anchor + 1) * 4)
  file:write(self.file:read(self.length and (self.length * 4) or "*a"))
end

--- Marray ------------------------------------------------------ {{{2

---@class Marray
---@field private trie integer[]
---@field private anchor integer?
---@field private buf_len integer?
---@field private buf string?
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
local Marray = { type = "Marray", close = NoopOperator }

function Marray.open(_, default, anchor, length, buf)
  local arr
  if length == nil or length ~= 0 then
    arr = { trie = {}, buf = buf, anchor = anchor, buf_len = length }
  else arr = { trie = default }
  end
  return setmetatable(arr, { __index = Marray })
end

function Marray:get(key)
  if self.buf and not self.trie[key] and key <= self.buf_len then
    local tail = 4 * (self.anchor + key + 1)
    self.trie[key] = Bytes.parseInt(self.buf:sub(tail - 3, tail))
  end
  return self.trie[key]
end

function Marray:set(key, value)
  self.trie[key] = value
end

function Marray:len()
  local maxn = table.maxn(self.trie)
  if self.buf_len and self.buf_len > maxn then
    maxn = self.buf_len
  end
  return maxn
end

function Marray:dump(file)
  local len, start = self:len(), 1
  file:write(Bytes.dumpInt(len))
  if self.buf then
    for i = 1, self.buf_len do
      if not self.trie[i] then
        local tail = 4 * (self.anchor + i + 1)
        file:write(self.buf:sub(tail - 3, tail))
      else file:write(Bytes.dumpInt(self.trie[i]))
      end
    end
    start = self.buf_len + 1
  end
  for i = start, len do
    file:write(Bytes.dumpInt(self.trie[i] or 0))
  end
end

--- Sarray ------------------------------------------------------ {{{2

---@class Sarray
---@field private buf string
---@field private anchor integer
---@field private length integer?
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
local Sarray = { type = "Sarray", close = NoopOperator, set = NoopOperator }

function Sarray.open(_, _, anchor, length, buf)
  return setmetatable({
    buf = buf,
    anchor = anchor,
    length = length,
  }, { __index = Sarray })
end

function Sarray:get(key)
  local tail = 4 * (self.anchor + key + 1)
  -- 去除检查提高性能
  -- if key > self.length then return 0 end
  return Bytes.parseInt(self.buf:sub(tail - 3, tail)) or 0
end

function Sarray:len()
  return self.length
end

function Sarray:dump(file)
  file:write(self.buf:sub(self.anchor, self.anchor + self.length + 1))
end

--- Datrie ------------------------------------------------------ {{{1

---@class Datrie
---@field private base Farray|Marray|Sarray
---@field private check Farray|Marray|Sarray
local Datrie = { INITIAL_STATE = 1, ROOT_CHECK = -2 }

---@class DatrieIterator
---@field private trie Datrie
---@field private root_state integer?
---@field private current_state integer?
---@field private bytes integer[]
local Iterator = {}

---@param file file*
---@param mode? "f"|"r"|"w": default as 'f'
---@param anchor integer
---@param length integer
---@param buffer_or_cache string|LRUCache
---@return Datrie
function Datrie.open(file, mode, anchor, length, buffer_or_cache)
  local Array = mode == "r" and Sarray or mode == "w" and Marray or Farray
  local base = Array.open(file, { 1 }, anchor, length, buffer_or_cache)
  local check = Array.open(file, { Datrie.ROOT_CHECK }, anchor + length + 1, length, buffer_or_cache)
  return setmetatable({ base = base, check = check }, { __index = Datrie })
end

function Datrie:close()
  self.base:close()
  self.check:close()
end

local counter = 0
function Datrie:dump(file)
  local len, spare = self.base:len(), 0
  for state = 1, len do
    if self:isSpare(state) then spare = spare + 1 end
  end
  print(("(%s): %d/%d -> %f%%"):format(self.base.type, spare, len, spare / len * 100))
  print(counter)

  self.base:dump(file)
  self.check:dump(file)
end

--- Utils ------------------------------------------------------- {{{2

function Datrie:isSpare(state, b, c)
  local base, check = (b or self.base:get(state)), (c or self.check:get(state))
  return (base == nil or base == 0) and (check == nil or check == 0)
end

function Datrie:isLeaf(state)
  local base = self.base:get(state)
  return (base and base < 0), base
end

function Datrie:isRoot(state, check)
  return (check or self.check:get(state)) == Datrie.ROOT_CHECK
end

function Datrie:markLeaf(state)
  local base = self.base:get(state)
  if base and base > 0 then
    self.base:set(state, -base)
  end
end

function Datrie:getBase(state)
  local base = self.base:get(state) or 0
  if self:isSpare(state, base) then return end
  return math.abs(base)
end

function Datrie:getCheck(state)
  if self:isSpare(state) then return end
  return self.check:get(state)
end

function Datrie:setLeafBase(state, value, makesure_leaf)
  if self:isSpare(state) or value >= 0 then return end
  if not makesure_leaf then
    local base = math.abs(self.base:get(state))
    for child_state = base + 255, base, -1 do
      if self.check:get(child_state) == state then
        return
      end
    end
  end
  self.base:set(state, value)
end

---@param state integer
---@param byte integer
---@param base integer?: for optimization
---@return integer?
function Datrie:step(state, byte, base)
  local next_state = (base or math.abs(self.base:get(state))) + byte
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

---@private
function Datrie:findAvailableBase(state, child_bytes, byte)
  local old_base = self.base:get(state)
  local new_base = math.abs(old_base) + 1 - 100
  new_base = new_base > 0 and new_base or 1
  while byte and not self:isSpare(new_base + byte)
    or not self:isUsable(child_bytes, new_base) or new_base == old_base do
    new_base = new_base + 1
  end
  return new_base
end

---@private
function Datrie:isUsable(child_bytes, new_base)
  for _, byte in ipairs(child_bytes) do
    if not self:isSpare(new_base + byte) then
      return false
    end
  end
  return true
end

---@private
function Datrie:rebase(state, new_base, child_bytes)
  local old_base = math.abs(self.base:get(state))
  if new_base > old_base then
    for i = 1, #child_bytes do
      local byte = child_bytes[i]
      local old_state, new_state = old_base + byte, new_base + byte
      self:migrate(old_state, new_state, state)
    end
  else
    for i = #child_bytes, 1, -1 do
      local byte = child_bytes[i]
      local old_state, new_state = old_base + byte, new_base + byte
      self:migrate(old_state, new_state, state)
    end
  end
  local is_leaf = self:isLeaf(state)
  self.base:set(state, new_base)
  if is_leaf then
    self:markLeaf(state)
  end
end

---@private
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

--- Getter ------------------------------------------------------ {{{2

function Datrie:getChildBytes(state)
  local result = {}
  local base = self:getBase(state)
  if base == nil then return result end
  for child_state = base + 255, base, -1 do
    if self.check:get(child_state) == state then
      local byte = child_state - base
      table.insert(result, byte)
    end
  end
  return result
end

function Datrie:getNextChild(state, ignore_leaf, anchor_byte)
  local is_leaf, base = self:isLeaf(state)
  if ignore_leaf and is_leaf then return nil end
  base = math.abs(base or 0)
  for byte = anchor_byte or 0, 255 do
    local child_state = self:step(state, byte, base)
    if child_state then
      return child_state, byte
    end
  end
  return nil
end

---@private
function Datrie:getByte(state, check)
  if self:isSpare(state, nil, check) then return end
  local base = math.abs(self.base:get(check or self.check:get(state)))
  return state - base
end

function Datrie:getValue(state, delimiter, n)
  local d = delimiter and string.byte(delimiter)
  local result, cnt, check = {}, 0, self.check:get(state)
  while not self:isRoot(state, check) do
    local byte = self:getByte(state, check)
    if byte == nil or d and byte == d or n and cnt >= n then break end
    table.insert(result, 1, byte)
    cnt = cnt + 1
    state = check
    check = self.check:get(state)
  end
  return result
end

--- Iterator ---------------------------------------------------- {{{1

function Iterator.new(trie, root_state)
  return setmetatable({ trie = trie, root_state = root_state, current_state = root_state, bytes = {} }, { __index = Iterator })
end

function Iterator:reroot(root_state)
  self.root_state = root_state
  self.current_state = root_state
  self.bytes = {}
end

function Iterator:move(byte)
  simeDebug("move to:", string.char(byte), byte, string.char(unpack(self.bytes)))
  if self.current_state == nil then return self end
  self.current_state = self.trie:step(self.current_state, byte)
  self.root_state = self.current_state
  self.bytes = {}
  return self
end

function Iterator:next()
  while true do
    if self.current_state == nil then return end
    local next_state, new_byte = self.trie:getNextChild(self.current_state, true)

    if next_state and new_byte then
      table.insert(self.bytes, new_byte)
      self.current_state = next_state
    else
      while self.bytes[1] do
        local current_byte = table.remove(self.bytes)
        local parent_state = self.trie:getCheck(self.current_state)
        assert(parent_state, "Invalid state")
        local sibling_state, sibling_byte = self.trie:getNextChild(parent_state, true, current_byte + 1)
        if sibling_state then
          table.insert(self.bytes, sibling_byte)
          self.current_state = sibling_state
          break
        else
          self.current_state = parent_state ~= self.root_state and parent_state or nil
        end
      end
    end

    if self.current_state == nil or self.trie:isLeaf(self.current_state) then
      simeDebug("next state:", self.current_state)
      return self.current_state
    end
  end
end

function Iterator:skip(n)
  for _ = 1, n do
    if self:next() == nil then break end
  end
  return self
end

function Iterator:isConsumed()
  return self.current_state == nil
end

function Iterator:reset()
  self.current_state = self.root_state
  self.bytes = {}
  return self
end

function Iterator:clear()
  self.root_state = nil
  return self:reset()
end

--- 1. Dict Loader ---------------------------------------------- {{{1

---@class Dict
---@field private key Datrie?
---@field private value Datrie?
---@field private dict_path string
---@field private dict_mode "f"|"r"|"w"
---@field candidate DatrieIterator?: all output items
local Dict = {}

---@param db_mode "f"|"r"|"w"
---@param dict_path string?
---@return Dict
function Dict.new(db_mode, dict_path)
  -- lazy loading
  return setmetatable({
    dict_path = dict_path,
    dict_mode = db_mode,
  }, { __index = Dict })
end

--- Key Value Set ----------------------------------------------- {{{2

---@class KeyValueSet
---@field keys string[]
---@field values string[]
---@field map table<string, string[]>
---@field reverse_map table<string, string>
---@field opts table<string, any>
local KeyValueSet = {}

function KeyValueSet.new(opts)
  return setmetatable({
    keys = {},
    values = {},
    map = {},
    reverse_map = {},
    opts = opts or {},
  }, { __index = KeyValueSet })
end

function KeyValueSet:updateReverse(key, value)
  local key_len = #key
  if Utf8.strLen(value) == 1 and key_len >= 3
    and (not self.reverse_map[value] or #self.reverse_map[value] < key_len) then
      self.reverse_map[value] = key
  end
end

function KeyValueSet:encode(word)
  local codes = {}
  for _, ch in Utf8.readStr(word) do
    local code = self.reverse_map[ch]
    if code == nil then return nil end
    table.insert(codes, code)
  end
  local len = #codes
  -- TODO: 自定义编码规则
  if len == 1 then return codes[1]
  elseif len == 2 then return codes[1]:sub(1, 2) .. codes[2]:sub(1, 2)
  elseif len == 3 then return codes[1]:sub(1, 1) .. codes[2]:sub(1, 1) .. codes[3]:sub(1, 2)
  elseif len > 3 then return codes[1]:sub(1, 1) .. codes[2]:sub(1, 1) .. codes[3]:sub(1, 1) .. codes[len]:sub(1, 1)
  else return nil
  end
end

function KeyValueSet:pushLine(line, skipped_head, opts)
  if not skipped_head then
    return line == opts.read_from
  elseif line:match("^#") then return true
  end
  local text, code, weight, stem, other = Dict.getColumns(line:gmatch("[^\t]+"), opts.columns)
  _, _ = weight, other -- TODO: 权重、其他
  if text == nil or code == nil then
    if text ~= nil and opts.auto_encode then
      self:push(self:encode(text), text)
    end
  elseif opts.algebra then
    local codes = { code }
    for _, algebra in ipairs(opts.algebra) do
      for _ = 1, #codes do
        local c = table.remove(codes, 1)
        for new_code in algebra(c) do
          table.insert(codes, new_code)
        end
      end
    end
    for _, c in ipairs(codes) do
      self:updateReverse(stem or c, text)
      self:push(c, text)
    end
  else
    self:updateReverse(stem or code, text)
    self:push(code, text)
  end
  return true
end

function KeyValueSet:load(filename, opts)
  opts = opts or {}
  for k, v in pairs(self.opts) do
    opts[k] = opts[k] or v
  end
  local skiped_head = not opts.read_from
  opts.columns = opts.columns or { "code", "text" }
  for line in io.lines(filename) do
    skiped_head = self:pushLine(line, skiped_head, opts)
  end
  return self
end

function KeyValueSet:asyncLoadStep(filename, opts, timer, callback)
  local skipped_head = not (opts and opts.read_from)
  local getNextLine = io.lines(filename)
  local function run_step()
    local line = getNextLine()
    if line then
      skipped_head = self:pushLine(line, skipped_head, opts)
      timer:start(0, 0, run_step)
    else
      callback()
    end
  end
  return run_step
end

function KeyValueSet:push(key, value)
  if not self.map[key] then
    self.map[key] = {}
  end
  table.insert(self.map[key], value)
  table.insert(self.keys, key)
  table.insert(self.values, value)
  return self
end

function KeyValueSet:build()
  sortAndUniquifyTable(self.keys)
  sortAndUniquifyTable(self.values)
  if self.opts.common_charset then
    local set = {}
    for line in io.lines(self.opts.common_charset) do
      set[line] = true
    end
    for _, tbl in pairs(self.map) do
      postponeUncommonWord(tbl, set)
    end
  end
  return self
end

--- Load, close and dump ---------------------------------------- {{{2

local HEADER_SIZE = 4

---@private
function Dict:load()
  local file = io.open(self.dict_path or "trie.bin", "rb") or io.tmpfile()
  assert(file, "Cannot open file and tmpfile")
  local buffer_or_cache, keys_len, values_len, value_anchor
  if self.dict_mode == "r" or self.dict_mode == "w" then
    buffer_or_cache = file:read("*a") or ""
    keys_len = Bytes.parseInt(buffer_or_cache:sub(HEADER_SIZE * 4 + 1, HEADER_SIZE * 4 + 4)) or 0
    value_anchor = HEADER_SIZE + 2 * keys_len + 2
    values_len = Bytes.parseInt(buffer_or_cache:sub(value_anchor * 4 + 1, value_anchor * 4 + 4)) or 0
    file:close()
  else
    buffer_or_cache = LRUCache.new(file, 128)
    file:seek("set", HEADER_SIZE * 4)
    keys_len = Bytes.parseInt(file:read(4)) or 0
    value_anchor = HEADER_SIZE + 2 * keys_len + 2
    file:seek("set", value_anchor * 4)
    values_len = Bytes.parseInt(file:read(4)) or 0
  end
  self.key = Datrie.open(file, self.dict_mode, HEADER_SIZE, keys_len, buffer_or_cache)
  self.value = Datrie.open(file, self.dict_mode, value_anchor, values_len, buffer_or_cache)
  assert(self.key and self.value, "Lookup table open failed.")
  self.candidate = Iterator.new(self.key)
end

function Dict:close()
  if not (self.key and self.value) then return end
  self.key:close()
  self.value:close()
end

function Dict:build(key_value)
  if not (self.key and self.value) then self:load() end
  print("building values...")
  for _, value in ipairs(key_value.values) do
    self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  end
  print("building keys...")
  for _, key in ipairs(key_value.keys) do
    self:buildMap(key_value.map[key], key)
  end
  return self
end

function Dict:asyncBuildStep(key_value, timer, callback)
  if not (self.key and self.value) then self:load() end
  return asyncIpairsStep(key_value.values, timer, function (_, value)
    self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  end, function()
    print("building keys...")
    timer:start(0, 0, asyncIpairsStep(key_value.keys, timer, function(_, key)
      self:buildMap(key_value.map[key], key)
    end, callback))
  end)
end

function Dict:buildMap(map, key)
  local key_state = self.key:insert(Datrie.INITIAL_STATE, { (key .. ' '):byte(1, -1) })
  local value_set = {}
  for i, value in ipairs(map) do
    local value_state = self.value:walk(value)
    if value_state and not value_set[value_state] then
      value_set[value_state] = true
      -- 不能用注释内容，循环疑似被优化展开了
      local state = self.key:insertByte(key_state, i)--#self.key:getChildBytes(key_state))
      state = self.key:setLeafBase(state, -value_state, true)
    end
  end
end

-- TODO: 一个不完善的用户造词，在 Engine.newWord 处调用
function Dict:push(key, value)
  if not (self.key and self.value) then self:load() end
  local value_state = self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  local key_state = self.key:insert(Datrie.INITIAL_STATE, { (key .. ' '):byte(1, -1) })
  local leaf_byte = 0
  while true do
    local leaf_state, byte = self.key:getNextChild(key_state, true, leaf_byte)
    if leaf_state and self.key:getBase(leaf_state) == value_state then
      break
    elseif byte then leaf_byte = byte + 1
    else
      key_state = self.key:insertByte(key_state, leaf_byte + 1)
      key_state = self.key:setLeafBase(key_state, -value_state, true)
      break
    end
  end
end

function Dict:dump(filename)
  if not (self.key and self.value) then self:load() end
  local file = io.open(filename or "trie.bin", "wb")
  if file == nil then return end
  local header = "DA\x00\x01U8\x42\x00ssssssss"
  assert(#header == HEADER_SIZE * 4, "Invalid header!")
  file:write(header)
  self.key:dump(file)
  self.value:dump(file)
  file:write("END") -- replace with checksum or CRC code
  file:close()
  print(("Dumped to %s!"):format(filename))
end

-- TODO: 待优化，未被调用
function Dict:convert(filename)
  if not (self.key and self.value) then self:load() end
  local f = io.open(filename, "w")
  if not f then return end
  local iter = self.candidate
  assert(iter)
  iter:reroot(Datrie.INITIAL_STATE)
  while not iter:isConsumed() do
    local state = iter:next()
    if not state then break end
    local key = string.char(unpack(self.key:getValue(state))):sub(1, -3)
    local id = iter.trie:getBase(state)
    assert(id)
    local value = self:getValue(id)
    f:write(key .. '\t' .. value .. '\n')
  end
  f:close()
end

--- Build Tools ------------------------------------------------- {{{2

function Dict.buildWith(filename, dicts, opts)
  local set = KeyValueSet.new(opts)
  if type(dicts) == "string" then
    set:load(dicts)
  elseif type(dicts) == "table" then
    for _, dict in ipairs(dicts) do
      if type(dict) == "string" then
        set:load(dict)
      elseif type(dict) == "table" then
        set:load(dict[1], dict[2])
      end
    end
  end
  Dict.new("w"):build(set:build()):dump(filename)
end

function Dict.getColumns(iter, order)
  local columns = {}
  for _, name in ipairs(order) do
    columns[name] = iter()
  end
  -- 文字、编码、权重、造词码、其他
  return columns.text, columns.code, columns.weight, columns.stem, columns.other
end

-- 处理码表中的码，code(pattern) -> new code(repl)
-- fuzz 和 abbrev 不予实现
local function generateOnceAlgebra(handler)
  return function(code)
    local not_consumed = true
    return function()
      if not_consumed then
        not_consumed = false
        return handler(code)
      end
    end
  end
end

function Dict.xform(pattern, repl)
  return generateOnceAlgebra(function(code)
    return code:gsub(pattern, repl)
  end)
end

function Dict.derive(pattern, repl)
  return function(code)
    local i = 0
    return function()
      i = i + 1
      if i == 1 then
        return code
      elseif i == 2 then
        local new_code = code:gsub(pattern, repl)
        return new_code ~= code and new_code or nil
      end
    end
  end
end

function Dict.xlit(pattern, repl)
  local map, repl_iter = {}, repl:gmatch(".")
  for char in pattern:gmatch(".") do
    map[char] = repl_iter()
  end
  return generateOnceAlgebra(function(code)
    for p, r in pairs(map) do
      code = code:gsub(p, r)
    end
    return code
  end)
end

function Dict.erase(pattern)
  return generateOnceAlgebra(function(code)
    return not code:match(pattern) and code or nil
  end)
end

--- Application oriented functions ------------------------------ {{{2

function Dict:reset()
  self.candidate:clear()
end

function Dict:renewCandidate(ctx, input)
  -- lazy loading
  if not (self.key and self.value) then self:load() end
  simeDebug("walk to:", input or ctx.menu.input)
  local state = self.key:walk(input or ctx.menu.input)
  if state == nil then return end
  self.candidate:reroot(state)
  ctx:loadCandidate(self)
end

function Dict:refineCandidate(ctx, byte)
  self.candidate:reset():move(byte)
  ctx:loadCandidate(self)
end

function Dict:getValue(state)
  return string.char(unpack(self.value:getValue(state)))
end

--- 2. Simple FSM Implements ------------------------------------ {{{1
--- Utils ------------------------------------------------------- {{{2

---@class Candidate
---@field text string
---@field comment string

---@param text string?
---@param comment string?
---@return Candidate
local function NewCandidate(text, comment)
  return {text = text or "", comment = comment}
end
local EmptyCandidate = NewCandidate()

---@class Macro
---@field name string
---@field catagory string
---@field display fun(Macro, Context, table):Candidate
---@field trigger fun(Macro, Context, table):boolean

---@class SwitchMacro: Macro
---@field switch string
local SwitchMacro = { catagory = "switch" }
SwitchMacro.__index = SwitchMacro

function SwitchMacro.new(switch)
  return setmetatable({ switch = switch }, SwitchMacro)
end

function SwitchMacro:display(ctx, _)
  if ctx.switches[self.switch] ~= nil then
    return NewCandidate(self.switch, tostring(ctx.switches[self.switch]))
  else
    return NewCandidate("")
  end
end

function SwitchMacro:trigger(ctx, _)
  -- TODO: 处理非布尔值属性
  local switch = ctx.switches[self.switch]
  if switch ~= nil and type(switch) == "boolean" then
    ctx.switches[self.switch] = not switch
  end
  return false
end

---@class EvalMacro: Macro
---@field hijack boolean
---@field expr fun(table):string
local EvalMacro = { catagory = "eval" }
EvalMacro.__index = EvalMacro

function EvalMacro.new(expr, hijack)
  return setmetatable({ expr = expr, hijack = hijack }, EvalMacro)
end

function EvalMacro:display(_, args)
  return NewCandidate(self.expr(args), self.catagory)
end

function EvalMacro:trigger(ctx, args)
  -- TODO: 当前使用方案的 eval 宏支持配置显示与结果计算分离
  -- 如果 expr 为 table 则在 display 与 trigger 阶段调用不同的函数
  ctx.menu.output = tostring(self.expr(args))
  return true
end

--- Base State -------------------------------------------------- {{{2

---@class State
---@field private db Dict?
local State = {}
State.__index = State

function State:get_ascii_composer(ctx, input)
  if input == KeyCode.Shift then return { 'toggle' }
  elseif ctx.switches.ascii_mode then return { 'normalProcess' }
  end
end

function State:process(ctx, input)
  local func = State:get_ascii_composer(ctx, input) or self:get_processor(input) or {}
  local f = func[1] and self[func[1]] or self.normalProcess
  return f(self, ctx, func.params or input)
end

---@class EmptyState: State
local EmptyState = setmetatable({}, State)
---@class ChineseState: State
---@field private db Dict
---@field private max_code_len integer
local ChineseState = setmetatable({}, State)
---@class MacroState: State
---@field private macros table<string, Macro[]>
local MacroState = setmetatable({}, State)
---@class NumberState: State
local NumberState = setmetatable({}, State)
---@class EnglishState: State
---@field private db Dict
local EnglishState = setmetatable({}, State)

-- For output the original input chars
function State:normalProcess(ctx, _)
  ctx.menu.output = nil
  ctx.menu.confirm = true
  ctx.menu:reset()
  if self.db then self.db:reset() end
  return self
end

function State:clear(ctx, _)
  ctx.menu.confirm = true
  ctx.menu:reset()
  if self.db then self.db:reset() end
  return EmptyState
end

function State:toggle(ctx, input)
  ctx.switches.ascii_mode = not ctx.switches.ascii_mode
  for _, event in ipairs(ctx.toggle_event) do event() end
  return self:clear(ctx, input)
end

--- Empty State ------------------------------------------------- {{{2

function EmptyState:get_processor(input)
  if input >= '0' and input <= '9' then return { 'number' }
  elseif input >= 'a' and input <= 'z' then return { 'letter' }
  elseif input >= 'A' and input <= 'Z' then return { 'english' }
  elseif input == '/' then return { 'toMacro' }
  elseif input >= '!' and input <= '~' then return { 'punct' }
  end
end

function EmptyState:letter(ctx, input)
  return ChineseState:letter(ctx, input)
end

function EmptyState:number(ctx, input)
  return NumberState:number(ctx, input)
end

function EmptyState:english(ctx, input)
  return EnglishState:letter(ctx, input)
end

function EmptyState:punct(ctx, input)
  local punct, menu = ctx.punct, ctx.menu
  menu.confirm = true

  if ctx.switches.ascii_punct then
    menu.output = menu.output .. input
  elseif type(punct[input]) == 'table' then
    local state = ctx.punc_state[input] or 1
    ctx.punc_state[input] = state % #punct[input] + 1
    menu.output = menu.output .. punct[input][state]
  else
    menu.output = menu.output .. punct[input]
  end
  return EmptyState
end

function EmptyState:toMacro(ctx, input)
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  return MacroState
end

--- Chinese State ----------------------------------------------- {{{2

function ChineseState:init(schema)
  local db = Dict.new(schema.db_mode, schema.db_path)
  self.db = db
  self.max_code_len = 4
end

function ChineseState:get_processor(input)
  if input >= '0' and input <= '9' then return { 'select', params = { id = input - '0' } }
  elseif input == ' ' then return { 'select' }
  elseif input == ';' then return { 'select', params = { id = 2 } }
  elseif input == '\'' then return { 'select', params = { id = 3 } }
  elseif input == KeyCode.Tab then return { 'select', params = { id = 4 } }
  elseif input == '[' then return { 'page', params = { is_up = false } }
  elseif input == ']' then return { 'page', params = { is_up = true } }
  elseif input == KeyCode.Cr then return { 'enter' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input >= 'a' and input <= 'z' then return { 'letter' }
  elseif input >= 'A' and input <= 'Z' then return { 'caps' }
  elseif input >= '!' and input <= '~' then return { 'punct' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  end
end

function ChineseState:letter(ctx, input)
  local menu = ctx.menu
  if self.max_code_len > 0 and #menu.input >= self.max_code_len then
    self:select(ctx, input)
  end

  local is_new_input = menu.input == ''
  menu.page_offset = 0
  menu.selected_candidate = 1
  menu.input = menu.input .. input

  menu.is_composing = true
  if is_new_input then
    self.db:renewCandidate(ctx)
  else
    self.db:refineCandidate(ctx, input:byte(1))
  end
  return ChineseState
end

function ChineseState:caps(ctx, input)
  self:select(ctx, input)
  ctx.menu.output = ctx.menu.output .. (ctx.switches.use_space and ' ' or '')
  return EmptyState:english(ctx, input)
end

function ChineseState:punct(ctx, input)
  self:select(ctx, input)
  return EmptyState:punct(ctx, input)
end

function ChineseState:select(ctx, input)
  local selected_cand = ctx.menu:getCandidate(input and input.id)
  -- 无可选项时使键失效
  if selected_cand == nil then
    if not ctx.switches.ignore_mismatch then return ChineseState
    else selected_cand = EmptyCandidate
    end
  end
  ctx.menu.output = ctx.menu.output .. selected_cand.text
  return self:clear(ctx, input)
end

function ChineseState:backspace(ctx, input)
  if ctx.menu:backspace() then
    ctx.menu.page_offset = 0
    self.db:renewCandidate(ctx)
    return ChineseState
  else return self:clear(ctx, input)
  end
end

function ChineseState:enter(ctx, input)
  ctx.menu.output = ctx.menu.input
  return self:clear(ctx, input)
end

function ChineseState:page(ctx, input)
  ctx.menu:page(self.db, ctx, not input or input.is_up)
  return ChineseState
end

function ChineseState:navigate(ctx, input)
  ctx.menu:navigate(self.db, ctx, input and input.is_forward)
  return ChineseState
end

--- Macro State ------------------------------------------------- {{{2

function MacroState:init(macros_set)
  -- TODO: 添加 substate 用于处理宏中的中文输入
  self.macros = {}
  for cmd, macros in pairs(macros_set) do
    self.macros[cmd] = macros
  end
end

function MacroState:get_processor(input)
  if input == '/' then return { 'slash' }
  elseif input == ' ' then return { 'confirm' }
    -- TODO: 合适吗？这样就无法在宏中输入数字
    -- 参考当前使用的宏的配置，添加配置项，要么全做普通字符处理，
    -- 要么当有匹配宏可使用时选择匹配宏
  elseif self.command and not self.command.hijack and input >= '1' and input <= '9' then return { 'confirm', params = { id = input - '0' } }
  elseif input == KeyCode.Cr then return { 'toEmpty' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input >= '!' and input <= '~' then return { 'letter' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  end
end

local function parseMacroCommand(input)
  local iter = input:gmatch("[^/]+")
  local cmd = iter()
  local args = {}
  while true do
    local arg = iter()
    if not arg then break end
    table.insert(args, arg)
  end
  return cmd, args
end

function MacroState:clear(ctx, input)
  self.command = nil
  return State:clear(ctx, input)
end

function MacroState:slash(ctx, input)
  if ctx.menu.input == '/' or self.command and not self.command.hijack then
    return self:punct(ctx, input)
  else return self:letter(ctx, input)
  end
end

function MacroState:letter(ctx, input)
  ctx.menu.display = {}
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  local cmd, args = parseMacroCommand(ctx.menu.input:sub(2))
  -- TODO: 抽象出一个新的 loadCandidate 函数，该模式下回删后无法刷新
  -- 如果可以的话可以再抽象出一个通用的迭代器，与原 loadCandidate 函数适配
  -- 还有一个通用的 dict 类，并将原 macros 字段替换为该类型
  -- 但原 loadCandidate 函数还是需要调整，与现有的 dict 耦合过深
  local macros = self.macros[cmd]
  if type(macros) == "table" then
    local hijack = false
    for i, macro in ipairs(macros) do
      ctx.menu.display[i] = macro:display(ctx, args)
      if macro.hijack then
        hijack = true
      end
    end
    self.command = { macros = macros, args = args, hijack = hijack }
  else self.command = nil
  end
  return MacroState
end

function MacroState:confirm(ctx, input)
  ctx.menu.output = ''
  local id = input and input.id or ctx.menu.selected_candidate
  if self.command then
    if self.command.macros[id]:trigger(ctx, self.command.args) then
      return self:clear(ctx, input)
    else
      ctx.menu.display[id] = self.command.macros[id]:display(ctx, self.command.args)
    end
  end
  return MacroState
end

function MacroState:punct(ctx, input)
  self:toEmpty(ctx, input)
  return EmptyState:punct(ctx, input)
end

function MacroState:toEmpty(ctx, input)
  ctx.menu.output = ctx.menu.input:sub(2):gsub('/', ' ')
  return self:clear(ctx, input)
end

function MacroState:backspace(ctx, input)
  ctx.menu.display = {}
  if ctx.menu:backspace() then
    -- TODO: 重复代码，待优化重构
    local cmd, args = parseMacroCommand(ctx.menu.input:sub(2))
    local macros = self.macros[cmd]
    if type(macros) == "table" and macros then
      local hijack = false
      for i, macro in ipairs(macros) do
        ctx.menu.display[i] = macro:display(ctx, args)
        if macro.hijack then
          hijack = true
        end
      end
      self.command = { macros = macros, args = args, hijack = hijack }
    else self.command = nil
    end
    return MacroState
  else return self:clear(ctx, input)
  end
end

function MacroState:navigate(ctx, input)
  -- TODO: 待优化简化
  local menu = ctx.menu
  local is_forward = input and input.is_forward or false
  local display_len = #ctx.menu.display
  if is_forward and menu.selected_candidate < display_len then
    menu.selected_candidate = menu.selected_candidate + 1
  elseif not is_forward and menu.selected_candidate > 1 then
    if menu.selected_candidate <= display_len then
      menu.selected_candidate = menu.selected_candidate - 1
    elseif display_len > 1 then
      menu.selected_candidate = display_len - 1
    elseif display_len == 1 then
      menu.selected_candidate = 1
    end
  end
  return MacroState
end

--- Number State ------------------------------------------------ {{{2

function NumberState:get_processor(input)
  if input >= '0' and input <= '9' or input == '.' or input == ':' then return { 'number' }
  elseif input == KeyCode.Cr or input == ' ' then return { 'confirm' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  end
end

function NumberState:number(ctx, input)
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  return NumberState
end

function NumberState:confirm(ctx, input)
  ctx.menu.output = ctx.menu.input
  return self:clear(ctx, input)
end

function NumberState:backspace(ctx, input)
  if ctx.menu:backspace() then return NumberState
  else return self:clear(ctx, input)
  end
end

function NumberState:normalProcess(ctx, input)
  self:confirm(ctx, input)
  return EmptyState:process(ctx, input)
end

--- English State ----------------------------------------------- {{{2

function EnglishState:init(schema)
  local db = Dict.new(schema.db_mode, schema.db_path)
  self.db = db
end

function EnglishState:get_processor(input)
  if input >= '0' and input <= '9' or input >= 'a' and input <= 'z'
    or input >= 'A' and input <= 'Z' or input == '\'' or input == '-'
    or input == '/' or input == '.' or input == '_' then return { 'letter' }
  elseif input == ' ' then return { 'confirm' }
  elseif input == ';' then return { 'confirm', params = { id = 2 } }
  elseif input == KeyCode.Cr then return { 'enter' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  elseif input == '[' then return { 'page', params = { is_up = false } }
  elseif input == ']' then return { 'page', params = { is_up = true } }
  end
end

function EnglishState:letter(ctx, input)
  local menu = ctx.menu
  local is_new_input = menu.input == ''
  menu.input = menu.input .. input
  menu.is_composing = true
  menu.selected_candidate = 1
  menu.page_offset = 0
  if is_new_input then
    self.db:renewCandidate(ctx, menu.input:lower())
  else
    self.db:refineCandidate(ctx, input:lower():byte(1))
  end
  return EnglishState
end

function EnglishState:select(ctx, input)
  local selected_cand = ctx.menu:getCandidate(input and input.id)
  if selected_cand == nil then
    if not ctx.switches.ignore_mismatch then selected_cand = NewCandidate(ctx.menu.input)
    else selected_cand = EmptyCandidate
    end
  end
  ctx.menu.output = ctx.menu.output .. selected_cand.text
  return self:clear(ctx, input)
end

function EnglishState:confirm(ctx, input)
  self:select(ctx, input)
  ctx.menu.output = ctx.menu.output .. (ctx.switches.use_space and ' ' or '')
  return EmptyState
end

function EnglishState:enter(ctx, input)
  ctx.menu.output = ctx.menu.input
  return self:clear(ctx, input)
end

function EnglishState:backspace(ctx, input)
  if ctx.menu:backspace() then
    self.db:renewCandidate(ctx, ctx.menu.input:lower())
    return EnglishState
  else return self:clear(ctx, input)
  end
end

function EnglishState:normalProcess(ctx, input)
  self:select(ctx, input)
  return EmptyState:process(ctx, input)
end

function EnglishState:navigate(ctx, input)
  ctx.menu:navigate(self.db, ctx, input and input.is_forward)
  return EnglishState
end

function EnglishState:page(ctx, input)
  ctx.menu:page(self.db, ctx, not input or input.is_up)
  return EnglishState
end

--- Context & Output -------------------------------------------- {{{1

---@class Menu
---@field input string
---@field selected_candidate integer
---@field display Candidate[]: items to be displayed, include items to be selected and input chars.
---@field is_composing boolean
---@field output string?: nil for origin input and '' for empty output, when confirm is true the output is written on the screen
---@field confirm boolean: whether the output should be written.
---@field page_offset integer: work with display and candidate, which range of candidate items will be displayed
local Menu = {}

function Menu.new()
  return setmetatable({
    input = '',
    is_composing = false,
    selected_candidate = 1,
    display = {},
    output = '',
    confirm = false,
    page_offset = 0,
  }, { __index = Menu })
end

function Menu:resetOutput()
  self.output, self.confirm = '', false
end

function Menu:reset()
  self.input, self.is_composing, self.selected_candidate = '', false, 1
  self.page_offset = 0
  for k = 1, #self.display do self.display[k] = nil end
end

---@param idx integer
---@return Candidate?
function Menu:getCandidate(idx)
  if idx then
    return self.display[idx]
  else
    return self.display[self.selected_candidate] or self.display[#self.display]
  end
end

function Menu:backspace()
  if #self.input > 1 then
    self.input = self.input:sub(1, -2)
    self.selected_candidate = 1
    return true
  end
  return false
end

---@param dict Dict
---@param ctx Context
function Menu:navigate(dict, ctx, is_forward)
  local display_len = #self.display
  if is_forward then
    if self.selected_candidate < display_len then
      self.selected_candidate = self.selected_candidate + 1
    elseif self:page(dict, ctx, true) then
      self.selected_candidate = 1
    end
  else
    if self.selected_candidate > 1 then
      if self.selected_candidate <= display_len then
        self.selected_candidate = self.selected_candidate - 1
      elseif display_len > 1 then
        self.selected_candidate = display_len - 1
      elseif display_len == 1 then
        self.selected_candidate = 1
      end
    elseif self:page(dict, ctx, false) then
      self.selected_candidate = #self.display
    end
  end
end

---@param dict Dict
---@param ctx Context
---@param is_up boolean
function Menu:page(dict, ctx, is_up)
  if is_up and not dict.candidate:isConsumed() then
    self.page_offset = self.page_offset + ctx.page_size
    ctx:loadCandidate(dict)
    return true
  elseif not is_up and self.page_offset > 0 then
    self.page_offset = self.page_offset - ctx.page_size
    -- TODO: use buffer to optimize
    dict.candidate:reset():skip(self.page_offset)
    ctx:loadCandidate(dict)
    return true
  end
  return false
end

---@class Context
---@field punct table<string, string>
---@field punc_state table<string, integer>
---@field page_size integer
---@field switches table<string, boolean|string>
---@field menu Menu
---@field toggle_event fun()[]
---
---@field current_schema string: TODO: 添加 Schema 类或 Dict 类加强，并可以
---                                    通过方法获取到相关信息
local Context = {}

function Context.new(user_config)
  ChineseState:init(user_config.zh or {})
  EnglishState:init(user_config.en or {})
  MacroState:init(user_config.macros or {})

  local punct = {  -- punct should include as much as keys
    [' '] = ' ', ['\t'] = '\t', ['`'] = '`', ['~'] = '·',
    ['.'] = '。', [','] = '，', ['/'] = '/', [';'] = '；', ['\''] = { '‘', '’' },
    ['<'] = '《', ['>'] = '》', ['?'] = '？', [':'] = '：', ['\"'] = { '“', '”' },
    ['['] = '【', [']'] = '】', ['\\'] = '、', ['-'] = '-', ['='] = '=',
    ['{'] = '〖', ['}'] = '〗', ['|'] = '|', ['_'] = '——', ['+'] = '+',
    ['!'] = '！', ['@'] = '@', ['#'] = '#', ['$'] = '￥', ['%'] = '%',
    ['^'] = '……', ['&'] = '&', ['*'] = '*', ['('] = '（', [')'] = '）',
  }
  if user_config and user_config.punct then
    local user_punct = user_config.punct
    for k, v in pairs(punct) do
      punct[k] = user_punct[k] or v
    end
  end

  local switches = {
    use_space = true,
    ignore_mismatch = false,
    ascii_punct = false,
    ascii_mode = true,
  }
  if user_config and user_config.switches then
    local user_switches = user_config.switches
    for k, _ in pairs(switches) do
      if user_switches[k] ~= nil then
        switches[k] = user_switches[k]
      end
    end
  end
  local toggle_event = user_config.toggle_event or {}

  return setmetatable({
    punct = punct,
    punc_state = {},

    menu = Menu.new(),
    page_size = 5,
    switches = switches,
    toggle_event = toggle_event,
  }, { __index = Context })
end

function Context:loadCandidate(dict)
  local candidate = dict.candidate
  self.menu.display = {}
  -- TODO: 优化去重逻辑，当前不考虑填满页
  local id_set = {}
  for i = 1, self.page_size do
    local state = candidate:next()
    if state == nil then break end
    local id = candidate.trie:getBase(state)
    local comment = "--" ---@type string?
    if id and not id_set[id] then
      id_set[id] = dict:getValue(id)
      simeDebug("load value:", id_set[id])
      -- TODO: 一个不成熟的编码提示
      comment = #candidate.bytes > 2 and string.char(unpack(candidate.bytes)):sub(1, -3) or nil
    end
    self.menu.display[i] = NewCandidate(id_set[id], comment)
  end
end

--- Interface --------------------------------------------------- {{{1

---@class Engine
---@field private context Context
---@field private state State
local Engine = {}

---@param user_config table?
---@return Engine
function Engine.new(user_config)
  return setmetatable({
    state = EmptyState,
    context = Context.new(user_config)
  }, { __index = Engine })
end

---@param input string
function Engine:processKey(input)
  self.context.menu:resetOutput()
  self.state = self.state:process(self.context, input)
end

function Engine:getMenu()
  return self.context.menu
end

function Engine:getStatus()
  return self.context.switches.ascii_mode and "En" or "中"
end

function Engine.newWord(key, value)
  ChineseState.db:push(key, value)
  ChineseState.db:dump("test.bin")
end

--- }}}

if arg[1] or not vim.fn then
  if #arg >= 3 and ("dump"):match(arg[1]) then
    print("building key-value set...")
    Dict.buildWith(arg[2], arg[3])
  elseif arg[2] and ("translate"):match(arg[1]) then
    local im = Engine.new({
      zh = {db_path = arg[3] or "db/zh.bin", db_mode="f"},
      en = {db_path = arg[4] or "db/en.bin", db_mode="f"},
    })
    local menu, result = im:getMenu(), ""
    for ch in arg[2]:gmatch(".") do
      im:processKey(ch)
      if menu.confirm then
        result = result .. (menu.output or ch)
      end
    end

    local display = menu.display
    if #display == 0 then print(result) end
    for _, cand in ipairs(display) do
      print(result .. cand.text)
    end
  end
end

return {
  KeyCode = KeyCode,
  Farray = Farray,
  Marray = Marray,
  Sarray = Sarray,
  KeyValueSet = KeyValueSet,
  Dict = Dict,
  Engine = Engine,
  Macro = { SwitchMacro = SwitchMacro, EvalMacro = EvalMacro }
}
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
