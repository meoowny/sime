#!/usr/bin/env -S nvim -ll
local bit = require "bit" -- used for signed 32 bit numbers
local Bytes = {}
local Utf8 = {}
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
local NoopOperator = function() end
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
local LRUNode = {}
LRUNode.__index = LRUNode
function LRUNode.new(key, value)
  return setmetatable({ key = key, value = value }, LRUNode)
end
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
  return Bytes.parseInt(self.cache:check(self.anchor + key)) or 0
end
function Farray:len()
  return self.length or self.file:seek('end') / 4
end
function Farray:dump(file)
  self.file:seek("set", (self.anchor + 1) * 4)
  file:write(self.file:read(self.length and (self.length * 4) or "*a"))
end
local Marray = { type = "Marray", close = NoopOperator }
function Marray.open(_, default, anchor, length, buf)
  local arr
  if length == nil or length ~= 0 then
    arr = { arr = {}, buf = buf, anchor = anchor, buf_len = length }
  else arr = { arr = default }
  end
  return setmetatable(arr, { __index = Marray })
end
function Marray:get(key)
  if self.buf and not self.arr[key] and key <= self.buf_len then
    local tail = 4 * (self.anchor + key + 1)
    self.arr[key] = Bytes.parseInt(self.buf:sub(tail - 3, tail))
  end
  return self.arr[key] or 0
end
function Marray:set(key, value)
  self.arr[key] = value
end
function Marray:len()
  local maxn = table.maxn(self.arr)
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
      if not self.arr[i] then
        local tail = 4 * (self.anchor + i + 1)
        file:write(self.buf:sub(tail - 3, tail))
      else file:write(Bytes.dumpInt(self.arr[i]))
      end
    end
    start = self.buf_len + 1
  end
  for i = start, len do
    file:write(Bytes.dumpInt(self.arr[i] or 0))
  end
end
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
  return Bytes.parseInt(self.buf:sub(tail - 3, tail)) or 0
end
function Sarray:len()
  return self.length
end
function Sarray:dump(file)
  file:write(self.buf:sub(self.anchor, self.anchor + self.length + 1))
end
local Datrie = { INITIAL_STATE = 1, ROOT_CHECK = -2 }
local Iterator = {}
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
function Datrie:step(state, byte, base)
  local next_state = (base or math.abs(self.base:get(state))) + byte
  return self.check:get(next_state) == state and next_state or nil
end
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
  local old_base = self.base:get(state)
  local new_base = math.abs(old_base) + 1 - 100
  new_base = new_base > 0 and new_base or 1
  while byte and not self:isSpare(new_base + byte)
    or not self:isUsable(child_bytes, new_base) or new_base == old_base do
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
function Datrie:walk(prefix)
  if prefix == nil then return end
  local state = self.INITIAL_STATE
  for _, byte in ipairs { prefix:byte(1, -1) } do
    if state == nil then break end
    state = self:step(state, byte)
  end
  return state
end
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
function Iterator.new(trie, root_state)
  return setmetatable({ trie = trie, root_state = root_state, current_state = root_state, bytes = {} }, { __index = Iterator })
end
function Iterator:reroot(root_state)
  self.root_state = root_state
  self.current_state = root_state
  self.bytes = {}
  return self
end
function Iterator:move(byte)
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
local Dict = {}
local DictTools = {}
function Dict.new(db_mode, dict_path)
  return setmetatable({
    dict_path = dict_path,
    dict_mode = db_mode,
  }, { __index = Dict })
end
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
  local text, code, weight, stem, other = DictTools.getColumns(line:gmatch("[^\t]+"), opts.columns)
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
function KeyValueSet:loadOpts(opts)
  opts = opts or {}
  for k, v in pairs(self.opts) do
    opts[k] = opts[k] or v
  end
  opts.columns = opts.columns or { "code", "text" }
  return opts
end
function KeyValueSet:load(filename, opts)
  opts = self:loadOpts(opts)
  local skipped_head = not opts.read_from
  for line in io.lines(filename) do
    skipped_head = self:pushLine(line, skipped_head, opts)
  end
  return self
end
function KeyValueSet:asyncLoadStep(filename, opts, timer, callback)
  opts = self:loadOpts(opts)
  local skipped_head = not opts.read_from
  local getNextLine = io.lines(filename)
  local function run_step()
    local line = getNextLine()
    if line then
      skipped_head = self:pushLine(line, skipped_head, opts)
      timer:start(0, 0, run_step)
    else callback()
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
local HEADER_SIZE = 4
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
      local state = self.key:insertByte(key_state, i)--#self.key:getChildBytes(key_state))
      state = self.key:setLeafBase(state, -value_state, true)
    end
  end
end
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
function Dict:reset()
  self.candidate:reroot()
end
function Dict:renewCandidate(ctx, input)
  if not (self.key and self.value) then self:load() end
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
function DictTools.buildWith(filename, dicts, opts)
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
function DictTools.asyncBuildWith(filename, dicts, opts, timer)
  local set = KeyValueSet.new(opts)
  print("Building dict...")
  set:asyncLoadStep(dicts, nil, timer, function()
    set:build()
    print("Dict has been built.")
    local dict = Dict.new("w")
    print("building values...")
    dict:asyncBuildStep(set, timer, function()
      print("Dumping dict...")
      dict:dump(filename)
      timer:close()
      timer:stop()
    end)()
  end)()
end
function DictTools.getColumns(iter, order)
  local columns = {}
  for _, name in ipairs(order) do
    columns[name] = iter()
  end
  return columns.text, columns.code, columns.weight, columns.stem, columns.other
end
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
function DictTools.xform(pattern, repl)
  return generateOnceAlgebra(function(code)
    return code:gsub(pattern, repl)
  end)
end
function DictTools.derive(pattern, repl)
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
function DictTools.xlit(pattern, repl)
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
function DictTools.erase(pattern)
  return generateOnceAlgebra(function(code)
    return not code:match(pattern) and code or nil
  end)
end
local function NewCandidate(text, comment)
  return {text = text or "", comment = comment}
end
local EmptyCandidate = NewCandidate()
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
  local switch = ctx.switches[self.switch]
  if switch ~= nil and type(switch) == "boolean" then
    ctx.switches[self.switch] = not switch
  end
  return false
end
local EvalMacro = { catagory = "eval" }
EvalMacro.__index = EvalMacro
function EvalMacro.new(expr, hijack)
  return setmetatable({ expr = expr, hijack = hijack }, EvalMacro)
end
function EvalMacro:display(_, args)
  return NewCandidate(self.expr(args), self.catagory)
end
function EvalMacro:trigger(ctx, args)
  ctx.menu.output = tostring(self.expr(args))
  return true
end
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
local EmptyState = setmetatable({}, State)
local ChineseState = setmetatable({}, State)
local MacroState = setmetatable({}, State)
local NumberState = setmetatable({}, State)
local EnglishState = setmetatable({}, State)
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
  ctx:toggle()
  return self:clear(ctx, input)
end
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
  local punct = ctx.punct
  ctx.menu.confirm = true
  if ctx.switches.ascii_punct then
    ctx:appendOutput(input)
  elseif type(punct[input]) == 'table' then
    local state = ctx.punc_state[input] or 1
    ctx.punc_state[input] = state % #punct[input] + 1
    ctx:appendOutput(punct[input][state])
  else
    ctx:appendOutput(punct[input])
  end
  return EmptyState
end
function EmptyState:toMacro(ctx, input)
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  return MacroState
end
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
  ctx:appendOutput(ctx.switches.use_space and ' ' or '')
  return EmptyState:english(ctx, input)
end
function ChineseState:punct(ctx, input)
  self:select(ctx, input)
  return EmptyState:punct(ctx, input)
end
function ChineseState:select(ctx, input)
  local selected_cand = ctx.menu:getCandidate(input and input.id)
  if selected_cand == nil then
    if not ctx.switches.ignore_mismatch then return ChineseState
    else selected_cand = EmptyCandidate
    end
  end
  ctx:appendOutput(selected_cand.text)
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
  ctx.menu:navigate(ctx, input and input.is_forward, self.db)
  return ChineseState
end
function MacroState:init(macros_set)
  self.macros = {}
  for cmd, macros in pairs(macros_set) do
    self.macros[cmd] = macros
  end
end
function MacroState:get_processor(input)
  if input == '/' then return { 'slash' }
  elseif input == ' ' then return { 'confirm' }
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
function MacroState:loadCandidate(ctx)
  local cmd, args = parseMacroCommand(ctx.menu.input:sub(2))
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
end
function MacroState:letter(ctx, input)
  ctx.menu.display = {}
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  self:loadCandidate(ctx)
  return MacroState
end
function MacroState:confirm(ctx, input)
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
    self:loadCandidate(ctx)
    return MacroState
  else return self:clear(ctx, input)
  end
end
function MacroState:navigate(ctx, input)
  ctx.menu:navigate(ctx, input and input.is_forward)
  return MacroState
end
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
  ctx:appendOutput(selected_cand.text)
  return self:clear(ctx, input)
end
function EnglishState:confirm(ctx, input)
  self:select(ctx, input)
  ctx:appendOutput(ctx.switches.use_space and ' ' or '')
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
  ctx.menu:navigate(ctx, input and input.is_forward, self.db)
  return EnglishState
end
function EnglishState:page(ctx, input)
  ctx.menu:page(self.db, ctx, not input or input.is_up)
  return EnglishState
end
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
function Menu:navigate(ctx, is_forward, dict)
  local display_len = #self.display
  if is_forward then
    if self.selected_candidate < display_len then
      self.selected_candidate = self.selected_candidate + 1
    elseif dict and self:page(dict, ctx, true) then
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
    elseif dict and self:page(dict, ctx, false) then
      self.selected_candidate = #self.display
    end
  end
end
function Menu:page(dict, ctx, is_up)
  if is_up and not dict.candidate:isConsumed() then
    self.page_offset = self.page_offset + ctx.page_size
    ctx:loadCandidate(dict)
    return true
  elseif not is_up and self.page_offset > 0 then
    self.page_offset = self.page_offset - ctx.page_size
    dict.candidate:reset():skip(self.page_offset)
    ctx:loadCandidate(dict)
    return true
  end
  return false
end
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
  local id_set = {}
  for i = 1, self.page_size do
    local state = candidate:next()
    if state == nil then break end
    local id = candidate.trie:getBase(state)
    local comment = "--" ---@type string?
    if id and not id_set[id] then
      id_set[id] = dict:getValue(id)
      comment = #candidate.bytes > 2 and string.char(unpack(candidate.bytes)):sub(1, -3) or nil
    end
    self.menu.display[i] = NewCandidate(id_set[id], comment)
  end
end
function Context:toggle()
  self.switches.ascii_mode = not self.switches.ascii_mode
  for _, event in ipairs(self.toggle_event) do event() end
end
function Context:appendOutput(output)
  self.menu.output = self.menu.output .. output
end
local Engine = {}
function Engine.new(user_config)
  return setmetatable({
    state = EmptyState,
    context = Context.new(user_config)
  }, { __index = Engine })
end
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
if arg[1] or not vim.fn then
  if #arg >= 3 and ("dump"):match(arg[1]) then
    print("building key-value set...")
    DictTools.buildWith(arg[2], arg[3])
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
local M = { buf_id = 0, win_id = 0, buildDict = DictTools.buildWith, newWord = Engine.newWord }
local config = {
  zh = {
    db_path = vim.fn.stdpath('config') .. '/db/zh.bin',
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
  macros = {
    set = {
      SwitchMacro.new("ascii_punct"),
      SwitchMacro.new("use_space"),
      SwitchMacro.new("ignore_mismatch"),
    },
    i = {
      EvalMacro.new(function(args)
        return table.concat(args, ' ')
      end, true),
    },
    date = {
      EvalMacro.new(function()
        return os.date("%Y-%m-%d")
      end),
      EvalMacro.new(function()
        return os.date("%Y年%m月%d日")
      end),
    },
    time = {
      EvalMacro.new(function()
        return os.date("%H:%M:%S")
      end),
      EvalMacro.new(function()
        return os.date("%Y%m%d%H%M")
      end),
      EvalMacro.new(function()
        return tostring(os.time())
      end),
    },
  },
  style = {
    show_candidates = true,
    preedit_type = nil,
    preedit_style = "inline",
    show_preedit_info = true,
  },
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
      local comment = v.comment and (" <" .. v.comment .. ">") or ""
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
local function get_virt_text(menu)
  local selected_candidate = menu.selected_candidate > #menu.display and #menu.display or menu.selected_candidate
  local cand = menu.display[selected_candidate]
  local comment = cand and cand.comment and ("[" .. cand.comment .. "]") or ""
  return cand and (cand.text .. comment) or ''
end
local function get_preedit_info(menu)
  local block_icon = "■"
  local selected_candidate = menu.selected_candidate > #menu.display and #menu.display or menu.selected_candidate
  local len = #menu.display
  if len < 1 then
    return {{block_icon:rep(3), "DiagnosticVirtualTextError"}}
  elseif len == 1 then
    return {{block_icon, "DiagnosticVirtualTextOk"}}
  else
    return {{block_icon:rep(selected_candidate - 1), "DiagnosticVirtualTextWarn"},
      {block_icon, "DiagnosticVirtualTextOk"},
      {block_icon:rep(len - selected_candidate), "DiagnosticVirtualTextWarn"}}
  end
end
local function set_preedit_extmark(menu, opts)
  if menu.is_composing then
    local mode = vim.fn.mode()
    if mode ~= "c" and mode ~= "n" then
      local virt_text = {}
      if opts.preedit_type == "preview" then
        virt_text = {{get_virt_text(menu), "Comment"}}
      elseif opts.preedit_type == "preview_all" then -- TODO:
      elseif opts.preedit_type == "both" then
        virt_text = {{menu.input, "Comment"}, {'(', "Comment"}, {get_virt_text(menu), "Comment"}, {')', "Comment"}}
      elseif opts.preedit_type == "composition" then
        virt_text = {{menu.input, "Comment"}}
      else -- if preedit_style == "none" --> virt_text = {}
      end
      table.insert(virt_text, 1, {" ", "Normal"})
      if opts.show_preedit_info then
        vim.list_extend(virt_text, get_preedit_info(menu))
      end
      local pos = vim.api.nvim_win_get_cursor(0)
      local ns = vim.api.nvim_create_namespace("sime")
      M.ext_id = vim.api.nvim_buf_set_extmark(0, ns, pos[1] - 1, pos[2], {id = M.ext_id, virt_text = virt_text, virt_text_pos = opts.preedit_style})
    end
  else
    if M.ext_id then
      vim.api.nvim_buf_del_extmark(0, vim.api.nvim_create_namespace("sime"), M.ext_id)
      M.ext_id = nil
    end
  end
end
local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    im:processKey(ch)
    local menu = im:getMenu()
    vim.schedule(function()
      if config.style.show_candidates then
        set_candidates_win(menu)
      end
      if config.style.preedit_type then
        set_preedit_extmark(menu, config.style)
      end
    end)
    if menu.confirm then
      local is_termcode = not menu.output and input:match("^<")
      local output = menu.output or is_termcode and vim.api.nvim_replace_termcodes(input, true, false, true) or input
      vim.api.nvim_feedkeys(output, vim.fn.mode(), not is_termcode)
    end
  end
end
function M.status()
  return M.im and M.im:getStatus() or '><'
end
function M.toggle()
  if M.im then M.im:processKey(KeyCode.Shift) end
end
function M.setup(user_config)
  for _, event in ipairs(user_config and user_config.toggle_event and config.toggle_event or {}) do
    table.insert(user_config.toggle_event, event)
  end
  config = vim.tbl_deep_extend('force', config, user_config or {})
  local im = Engine.new(config)
  local convert = {
    ['<ESC>'] = KeyCode.Esc, ['<CR>'] = KeyCode.Cr, ['<SPACE>'] = ' ', ['<TAB>'] = KeyCode.Tab, ['<BS>'] = KeyCode.Delete, ['<C-H>'] = KeyCode.Delete,
    ['<C-n>'] = KeyCode.Down, ['<C-p>'] = KeyCode.Up,
  }
  vim.b.keymap_name = config.im_name
  M.im = im
  vim.api.nvim_set_hl(0, "SimeSelected", {fg = "#66ccff"})
  for i = 33, 126 do -- keymap set: all puncs and letters
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
  local toggle_key = user_config and user_config.toggle_key
  if toggle_key then
    vim.keymap.set('l', toggle_key, handler(im, toggle_key, KeyCode.Shift), { expr = true })
  end
end
vim.api.nvim_create_user_command("SimeDump", function(opts)
  local timer = vim.uv.new_timer()
  assert(timer)
  DictTools.asyncBuildWith(opts.fargs[2], opts.fargs[1], nil, timer)
end, { nargs = "+", complete = "file" })
return M
