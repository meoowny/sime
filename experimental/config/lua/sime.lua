#!/usr/bin/env -S nvim -ll
local bit = require "bit" -- used for signed 32 bit numbers
local ffi = require "ffi"
local HEADER_SIZE = 4
local TAIL = "TRIE"
local KeyCode = {
  Left = '\02',
  Right = '\06',
  Up = '\016',
  Down = '\014',
  Esc = '\027',
  Delete = '\b',
  Tab = '\t',
  Cr = '\n',
  Shift = '\015',
}
local bnot, band, bor, bxor, lshift, rshift = bit.bnot, bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift
local Object = {}
function Object:init() end
local function Class(static_members, parent)
  local class = static_members or {}
  class.__index = class
  class.super = parent or Object
  local meta_class = { __index = class.super }
  class.mt = meta_class -- 用于优化 __call，如 Num64 处可以减少一次 init 调用
  function meta_class:__call(...)
    local obj = setmetatable({}, class)
    obj:init(...)
    return obj
  end
  return setmetatable(class, meta_class)
end
local NoopOperator = function() end
local Bytes = {}
function Bytes.parseInt(str)
  if not str or #str < 4 then return end
  local b1, b2, b3, b4 = str:byte(1, 4)
  return lshift(b1, 24) + lshift(b2, 16) + lshift(b3, 8) + b4
end
function Bytes.getBytesBE(num)
  local b1 = bit.band(rshift(num, 24), 0xff)
  local b2 = bit.band(rshift(num, 16), 0xff)
  local b3 = bit.band(rshift(num, 8), 0xff)
  local b4 = bit.band(rshift(num, 0), 0xff)
  return b1, b2, b3, b4
end
local Utf8 = {}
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
local Num64 = Class()
function Num64.mt:__call(hi, lo)
  return setmetatable({ hi = hi, lo = lo }, Num64)
end
function Num64:clone()
  return setmetatable({ hi = self.hi, lo = self.lo }, Num64)
end
function Num64:__tostring()
  return ("%08X"):format(self.hi):sub(-8, -1) .. ("%08X"):format(self.lo):sub(-8, -1)
end
function Num64:hexBE()
  return string.char(Bytes.getBytesBE(self.hi)) .. string.char(Bytes.getBytesBE(self.lo))
end
function Num64:standarlize()
  self.hi = band(self.hi, 0xffffffff)
  self.lo = band(self.lo, 0xffffffff)
  return self
end
function Num64.carry(n)
  return n > 0xffffffff and 1 or 0
end
function Num64.positive(n)
  return n % 0x100000000 -- Lua 的取模运算会直接将负数处理为正数
end
function Num64:hasBit(n)
  if n < 32 then return band(self.lo, lshift(1, n)) ~= 0
  elseif n < 64 then return band(self.hi, lshift(1, n - 32)) ~= 0
  else return false
  end
end
function Num64:add(other)
  self.lo = self.positive(self.lo) + self.positive(other.lo)
  self.hi = (self.hi + other.hi + self.carry(self.lo)) % 0x100000000
  return self
end
function Num64:neg()
  self:standarlize()
  local lo = self.positive(bnot(self.lo)) + 1
  local hi = bnot(self.hi) + self.carry(lo)
  return Num64(hi, lo)
end
function Num64:mul(other)
  local multiplicand = self:clone()
  self.hi, self.lo = 0, 0
  for offset = 0, 63 do
    if other:hasBit(offset) then
      self:add(multiplicand)
    end
    multiplicand:lshiftOne()
  end
  return self
end
function Num64:xor(other)
  self.hi, self.lo = bxor(self.hi, other.hi), bxor(self.lo, other.lo)
  return self
end
function Num64:xorRshift(n)
  self:standarlize()
  if n < 32 then
    self.lo = bxor(self.lo, bor(rshift(self.lo, n), lshift(self.hi, 32 - n)))
    self.hi = bxor(self.hi, rshift(self.hi, n))
  else
    self.lo = bxor(self.lo, rshift(self.hi, n - 32))
    self.hi = bxor(self.hi, 0)
  end
  return self
end
function Num64:lshiftOne()
  self.hi = bor(lshift(self.hi, 1), rshift(self.lo, 31))
  self.lo = lshift(self.lo, 1)
  return self
end
function Num64:__lt(other)
  self:standarlize()
  other:standarlize()
  return self.positive(self.hi) < self.positive(other.hi)
      or self.hi == other.hi
      and self.positive(self.lo) < self.positive(other.lo)
end
function Num64:rotl(n)
  local hi, lo = self.lo, self.hi
  if n < 32 then
    hi = bor(lshift(self.hi, n), rshift(self.lo, 32 - n))
    lo = bor(lshift(self.lo, n), rshift(self.hi, 32 - n))
  elseif n > 32 then
    hi = bor(lshift(self.lo, n - 32), rshift(self.hi, 64 - n))
    lo = bor(lshift(self.hi, n - 32), rshift(self.lo, 64 - n))
  end
  self.hi, self.lo = hi, lo
  return self
end
function Num64.readUintLE(data, pos)
  return bor(
    lshift(data[pos + 0], 0),
    lshift(data[pos + 1], 8),
    lshift(data[pos + 2], 16),
    lshift(data[pos + 3], 24)
  )
end
function Num64.readU32LE(data, pos)
  return Num64(0, Num64.readUintLE(data, pos))
end
function Num64.readU64LE(data, pos)
  return Num64(Num64.readUintLE(data, pos + 4), Num64.readUintLE(data, pos))
end
local XXH64 = Class()
local PRIME64_1 = Num64(0x9E3779B1, 0x85EBCA87)
local PRIME64_2 = Num64(0xC2B2AE3D, 0x27D4EB4F)
local PRIME64_3 = Num64(0x165667B1, 0x9E3779F9)
local PRIME64_4 = Num64(0x85EBCA77, 0xC2B2AE63)
local PRIME64_5 = Num64(0x27D4EB2F, 0x165667C5)
function XXH64:init(seed)
  seed = seed or Num64(0, 0)
  self.seed = seed
  self.acc = {
    seed:clone():add(PRIME64_1):add(PRIME64_2),
    seed:clone():add(PRIME64_2),
    seed:clone(),
    seed:clone():add(PRIME64_1:neg()),
  }
  self.total_len = Num64(0, 0)
  self.buf, self.buf_ptr = {}, 1
end
function XXH64.round(acc, lane)
  return acc:add(lane:mul(PRIME64_2)):rotl(31):mul(PRIME64_1)
end
function XXH64:processStripe()
  local lane1 = Num64.readU64LE(self.buf, 1)
  self.acc[1] = XXH64.round(self.acc[1], lane1)
  local lane2 = Num64.readU64LE(self.buf, 9)
  self.acc[2] = XXH64.round(self.acc[2], lane2)
  local lane3 = Num64.readU64LE(self.buf, 17)
  self.acc[3] = XXH64.round(self.acc[3], lane3)
  local lane4 = Num64.readU64LE(self.buf, 25)
  self.acc[4] = XXH64.round(self.acc[4], lane4)
end
function XXH64.mergeAccumulator(acc, accN)
  return acc:xor(XXH64.round(Num64(0, 0), accN:clone())):mul(PRIME64_1):add(PRIME64_4)
end
function XXH64:convergenceAccumulator()
  local acc = self.acc[1]:clone():rotl(1):add(self.acc[2]:clone():rotl(7))
      :add(self.acc[3]:clone():rotl(12)):add(self.acc[4]:clone():rotl(18))
  acc = XXH64.mergeAccumulator(acc, self.acc[1])
  acc = XXH64.mergeAccumulator(acc, self.acc[2])
  acc = XXH64.mergeAccumulator(acc, self.acc[3])
  acc = XXH64.mergeAccumulator(acc, self.acc[4])
  return acc
end
function XXH64:update(data)
  for pos = 1, #data do
    self.buf[self.buf_ptr] = data[pos]
    self.buf_ptr = self.buf_ptr + 1
    if self.buf_ptr > 32 then
      self:processStripe()
      self.buf_ptr = 1
    end
  end
  self.total_len:add(Num64(0, #data))
  return self
end
function XXH64:finish()
  local acc = self.total_len < Num64(0, 32)
      and self.seed:clone():add(PRIME64_5)
      or self:convergenceAccumulator()
  acc:add(self.total_len)
  local pos = 1
  local remaining_len = self.buf_ptr - 1
  while remaining_len >= 8 do
    local lane = Num64.readU64LE(self.buf, pos)
    acc:xor(XXH64.round(Num64(0, 0), lane)):rotl(27):mul(PRIME64_1):add(PRIME64_4)
    remaining_len = remaining_len - 8
    pos = pos + 8
  end
  if remaining_len >= 4 then
    local lane = Num64.readU32LE(self.buf, pos)
    acc:xor(lane:mul(PRIME64_1)):rotl(23):mul(PRIME64_2):add(PRIME64_3)
    remaining_len = remaining_len - 4
    pos = pos + 4
  end
  while remaining_len >= 1 do
    local lane = Num64(0, self.buf[pos])
    acc:xor(lane:mul(PRIME64_5)):rotl(11):mul(PRIME64_1)
    remaining_len = remaining_len - 1
    pos = pos + 1
  end
  return acc:xorRshift(33):mul(PRIME64_2):xorRshift(29):mul(PRIME64_3):xorRshift(32)
end
local Matcher = Class()
function Matcher:init(alphabet)
  self.alphabet = {}
  for i = 0, 256 / 32 - 1 do
    self.alphabet[i] = 0
  end
  for _, byte in ipairs{ alphabet:byte(1, -1) } do
    self.alphabet[rshift(byte, 5)] = bor(self.alphabet[rshift(byte, 5)], lshift(1, byte % 32))
  end
end
function Matcher:match(char)
  local byte = char:byte(1)
  return band(self.alphabet[rshift(byte, 5)], lshift(1, byte % 32)) ~= 0
end
local function stableSort(tbl, cmp)
  local len = #tbl
  for i = len, 1, -1 do
    local no_swap = true
    for j = 1, i - 1 do
      if cmp(tbl[j], tbl[j+1]) then
        tbl[j], tbl[j+1] = tbl[j+1], tbl[j]
        no_swap = false
      end
    end
    if no_swap then break end
  end
end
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
local LRUNode = Class()
function LRUNode.mt:__call(key, value)
  return setmetatable({ key = key, value = value }, LRUNode)
end
local LRUCache = Class({ page_size = 4096 })
function LRUCache:init(file, capacity)
  assert(capacity > 0, "Capacity must be positive")
  self.file = file
  self.capacity, self.size = capacity, 0
  self.hashmap = {}
  self.head = LRUNode(nil, nil)
  self.tail = LRUNode(nil, nil)
  self.ins_counter, self.page_fault_counter = 0, 0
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
  local page_id = rshift(pos, 10)
  local anc = pos * 4 % self.page_size + 1
  local node = self.hashmap[page_id]
  self.ins_counter = self.ins_counter + 1
  if node then self:_move_to_head(node)
  else
    self.page_fault_counter = self.page_fault_counter + 1
    self.file:seek("set", page_id * self.page_size)
    local block = self.file:read(self.page_size)
    node = LRUNode(page_id, block)
    self.hashmap[page_id] = node
    self:_insert_to_head(node)
    if self.size >= self.capacity then
      local removed = self:_remove_node(self.tail.prev)
      self.hashmap[removed.key] = nil
    else self.size = self.size + 1
    end
  end
  return node.value and node.value:sub(anc, anc + 3)
end
local HasherWriter = Class({size = 4096})
function HasherWriter:init(hasher, file)
  self.ptr, self.buffer, self.hasher, self.file = 1, {}, hasher, file
end
function HasherWriter:write(str_or_byte, ...)
  local bytes, data
  if ... == nil then
    data = str_or_byte
    bytes = { str_or_byte:byte(1, -1) }
  else
    data = string.char(str_or_byte, ...)
    bytes = {str_or_byte, ...}
  end
  self.file:write(data)
  for _, byte in ipairs(bytes) do
    self.buffer[self.ptr] = byte
    self.ptr = self.ptr + 1
    if self.ptr > self.size then
      self.hasher:update(self.buffer)
      self.ptr = 1
    end
  end
end
function HasherWriter:close()
  for i = self.size, self.ptr, -1 do
    table.remove(self.buffer, i)
  end
  self.hasher:update(self.buffer)
  local hash = self.hasher:finish()
  self.file:seek("set", 8)
  self.file:write(hash:hexBE())
  self.file:close()
  return hash
end
local ArrayCompressor = Class()
function ArrayCompressor:init(writer)
  self.writer = writer
end
function ArrayCompressor:writeAll(data)
  local len = #data
  if len % 4 ~= 0 then return end
  for i = 1, len, 4 do
    self:write(data:sub(i, i + 3))
  end
end
function ArrayCompressor:write(dumped_num, ...)
  local num_len, byte, low_bytes
  if ... == nil then
    num_len = #dumped_num
    byte = dumped_num:byte(2)
    low_bytes = dumped_num:sub(3, 4)
  else
    num_len = #{...} + 1
    local high_byte, low_byte1, low_byte2 = ...
    byte, low_bytes = high_byte, string.char(low_byte1, low_byte2)
  end
  if num_len ~= 4 then return self:writeAll(dumped_num) end
  if ... == nil and dumped_num == TAIL then return end
  if byte ~= self.last_byte or self.count >= 0xff then
    if self.last_byte then
      self.writer:write(self.count, self.last_byte)
      self.writer:write(self.buffer)
    end
    self.buffer = low_bytes
    self.count = 0
  else
    self.buffer = self.buffer .. low_bytes
    self.count = self.count + 1
  end
  self.last_byte = byte
  return true
end
function ArrayCompressor:flush()
  if self.buffer and self.buffer ~= '' and self.last_byte then
    self.writer:write(self.count, self.last_byte)
    self.writer:write(self.buffer)
    self.buffer, self.last_byte, self.count = nil, nil, nil
  end
end
local ArrayDecompressor = Class()
function ArrayDecompressor:init(file)
  self.reader = file
  self.count = 0
end
function ArrayDecompressor:readAllTo(file)
  for _ = 1, self.count do
    file:write(self.header, self.reader:read(2))
  end
  self.count = 0
  local fin = self.reader
  while true do
    local current = fin:read(4)
    if current and current == TAIL then break end
    local count, byte = current:byte(1, 2)
    local high = byte >= 0x80 and 0xff or 0x00
    local header = string.char(high, byte)
    file:write(header, current:sub(3, 4))
    for _ = 1, count do
      file:write(header, fin:read(2))
    end
  end
end
local Farray = Class({ type = "Farray", set = NoopOperator, resize = NoopOperator, scaleDown = NoopOperator })
function Farray:init(file, _, anchor, length, cache)
  self.file = file
  self.cache = cache
  self.anchor = anchor
  self.length = length
end
function Farray:close()
  self.file:close()
end
function Farray:get(key)
  return Bytes.parseInt(self.cache:check(self.anchor + key)) or 0
end
function Farray:len()
  return assert(self.length)
end
function Farray:dump(writer)
  self.file:seek("set", (self.anchor + 1) * 4)
  writer:write(self.file:read(self.length and (self.length * 4) or "*a"))
end
local Marray = Class({ type = "Marray", close = NoopOperator, resize = NoopOperator, scaleDown = NoopOperator })
function Marray:init(_, default, anchor, length, buf)
  if length == nil or length ~= 0 then
    self.arr, self.buf = {}, buf
    self.anchor, self.buf_len = anchor, length
  else self.arr = default
  end
end
function Marray:get(key)
  if not self.arr[key] and self.buf and key <= self.buf_len then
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
function Marray:dump(writer)
  local len, start = self:len(), 1
  writer:write(Bytes.getBytesBE(len))
  if self.buf then
    for i = 1, self.buf_len do
      if not self.arr[i] then
        local tail = 4 * (self.anchor + i + 1)
        writer:write(self.buf:sub(tail - 3, tail))
      else writer:write(Bytes.getBytesBE(self.arr[i]))
      end
    end
    start = self.buf_len + 1
  end
  for i = start, len do
    writer:write(Bytes.getBytesBE(self.arr[i] or 0))
  end
end
local Barray = Class({ type = "Barray", close = NoopOperator })
function Barray:init(_, default)
  self.size = math.max(20, #default)
  self.arr = ffi.new("int[?]", self.size + 1)
  for i, v in ipairs(default or {}) do
    self.arr[i] = v
  end
end
function Barray:resize(size)
  local arr = ffi.new("int[?]", size + 1)
  ffi.copy(arr, self.arr, math.min(self.size, size) * 4 + 4)
  self.arr = arr
  self.size = size
end
function Barray:scaleDown()
  for i = self.size, 0, -1 do
    if self.arr[i] ~= 0 then
      self:resize(i)
      break
    end
  end
end
function Barray:get(key)
  if key > self.size then return 0 end
  return self.arr[key]
end
function Barray:set(key, value)
  if key > self.size then return end
  self.arr[key] = value or 0
end
function Barray:len()
  return self.size
end
function Barray:dump(writer)
  local len = self:len()
  writer:write(Bytes.getBytesBE(len))
  for i = 1, len do
    writer:write(Bytes.getBytesBE(self.arr[i]))
  end
end
local Sarray = Class({ type = "Sarray", close = NoopOperator, set = NoopOperator, resize = NoopOperator, scaleDown = NoopOperator })
function Sarray:init(_, _, anchor, length, buf)
  self.buf = buf
  self.anchor = anchor
  self.length = length
end
function Sarray:get(key)
  local tail = 4 * (self.anchor + key + 1)
  return Bytes.parseInt(self.buf:sub(tail - 3, tail)) or 0
end
function Sarray:len()
  return self.length
end
function Sarray:dump(writer)
  writer:write(self.buf:sub(self.anchor, self.anchor + self.length + 1))
end
local Datrie = Class({ INITIAL_STATE = 1, ROOT_CHECK = -2 })
function Datrie:init(file, mode, anchor, length, buffer_or_cache)
  local Array = mode == "r" and Sarray or mode == "w" and Marray or mode == "b" and Barray or Farray
  self.base = Array(file, { 1 }, anchor, length, buffer_or_cache)
  self.check = Array(file, { Datrie.ROOT_CHECK }, anchor + length + 1, length, buffer_or_cache)
end
function Datrie:close()
  self.base:close()
  self.check:close()
end
function Datrie:dump(writer, need_compress)
  local len, spare = self.base:len(), 0
  for state = 1, len do
    if self:isSpare(state) then spare = spare + 1 end
  end
  print(("(%s): %d/%d -> %f%%"):format(self.base.type, spare, len, spare / len * 100))
  if need_compress then
    local compressor = ArrayCompressor(writer)
    self.base:dump(compressor)
    self.check:dump(compressor)
    compressor:flush()
  else
    self.base:dump(writer)
    self.check:dump(writer)
  end
end
function Datrie:resize(size)
  if self.base.resize and self.base:len() <= size then
    local s = size * 2
    self.base:resize(s)
    self.check:resize(s)
  end
end
function Datrie:scaleDown()
  if self.base.scaleDown then
    self.base:scaleDown()
    self.check:scaleDown()
  end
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
    local child_bytes, conflict_child_bytes = {}, {}
    self:forEachChildByte(state, function(bt)
      table.insert(child_bytes, bt)
    end)
    self:forEachChildByte(conflict_state, function(bt)
      table.insert(conflict_child_bytes, bt)
    end)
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
  local old_base = self.base:get(old_state)
  self.base:set(new_state, old_base)
  self.check:set(new_state, parent_state)
  old_base = math.abs(old_base)
  self:forEachChildByte(old_state, function(byte)
    self.check:set(old_base + byte, new_state)
  end)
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
function Datrie:forEachChildByte(state, callback)
  local base = self:getBase(state)
  if base == nil then return end
  for child_state = base + 255, base, -1 do
    if self.check:get(child_state) == state then
      local byte = child_state - base
      callback(byte)
    end
  end
end
function Datrie:getSiblingChild(state, ignore_leaf, anchor_byte, backward)
  local is_leaf, base = self:isLeaf(state)
  if ignore_leaf and is_leaf then return nil end
  base = math.abs(base or 0)
  for byte = anchor_byte or backward and 255 or 0, backward and 0 or 255, backward and -1 or 1 do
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
local DictMetaInfo = Class()
function DictMetaInfo:init(header)
  assert(#header >= HEADER_SIZE * 4)
  self.main_version = header:byte(3)
  self.minor_version = header:byte(4)
  self.encoding_type = header:sub(5, 6)
  local size_number = header:byte(7)
  self.trie_number = size_number % 16
  self.element_size = math.floor(size_number / 16)
  local flags = header:byte(8)
  self.flag_le = band(flags, 1) ~= 0
  self.flag_rev = band(flags, 2) ~= 0
  self.flag_chk = band(flags, 4) ~= 0
  self.flag_vld = band(flags, 8) ~= 0
  self.flag_cps = band(flags, 16) ~= 0
  self.hash = header:sub(9, 16)
  local header_size = HEADER_SIZE
  if self.flag_rev then
    header_size = header_size + 2
  else return
  end
  assert(#header == header_size * 4)
  self.origin_hash = header:sub(17, 24)
end
local Dict = Class({ INITIAL_KEY = Datrie.INITIAL_STATE })
function Dict:init(db_mode, dict_path, origin_dict, meta_info)
  self.dict_path = dict_path or "trie.bin"
  self.dict_mode = db_mode
  self.origin_dict = origin_dict
  self.meta_info = meta_info
end
function Dict:isLoaded()
  return self.key and self.value
end
function Dict:load()
  if self.origin_dict and not self.origin_dict:isLoaded() then
    self.origin_dict:load()
  end
  local file = assert(io.open(self.dict_path, "rb") or io.tmpfile(), "Cannot open tmpfile")
  local header_size = HEADER_SIZE
  local header = file:read(header_size * 4)
  if header then -- 从文件加载，而非新建字典
    if header:byte(8) % 4 >= 2 then -- 反查码表额外读取一个哈希值数据
      header_size = HEADER_SIZE + 2
      local origin_dict_hash = file:read(2 * 4)
      header = header .. origin_dict_hash
      assert(origin_dict_hash == self.origin_dict.meta_info.hash, "Unmatched origin dict.")
    end
    self.meta_info = self.meta_info or DictMetaInfo(header)
    if self.meta_info.flag_cps then
      local f = assert(io.tmpfile(), "Cannot open tmpfile")
      f:write(header)
      ArrayDecompressor(file):readAllTo(f)
      f:write(TAIL)
      f:flush()
      file:close()
      file = f
    end
  end
  file:seek("set")
  local buffer_or_cache, keys_len, values_len, value_anchor
  if self.dict_mode == "r" or self.dict_mode == "w" then
    buffer_or_cache = file:read("*a") or ""
    keys_len = Bytes.parseInt(buffer_or_cache:sub(header_size * 4 + 1, header_size * 4 + 4)) or 0
    value_anchor = header_size + 2 * keys_len + 2
    values_len = Bytes.parseInt(buffer_or_cache:sub(value_anchor * 4 + 1, value_anchor * 4 + 4)) or 0
    file:close()
  else
    buffer_or_cache = LRUCache(file, 128)
    keys_len = Bytes.parseInt(buffer_or_cache:check(header_size)) or 0
    value_anchor = header_size + 2 * keys_len + 2
    values_len = Bytes.parseInt(buffer_or_cache:check(value_anchor)) or 0
  end
  self.key = Datrie(file, self.dict_mode, header_size, keys_len, buffer_or_cache)
  self.value = self.origin_dict and self.origin_dict.value or Datrie(file, self.dict_mode, value_anchor, values_len, buffer_or_cache)
  assert(self.key and self.value, "Lookup table open failed.")
end
function Dict:close()
  if not self:isLoaded() then return end
  self.key:close()
  self.value:close()
end
function Dict:build(key_value)
  if not self:isLoaded() then self:load() end
  if not self.origin_dict then
    print("building values...")
    for _, value in ipairs(key_value.values) do
      local state = self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
      if key_value.has_weights then
        state = self.value:insertByte(state, 9) -- '\t'
        self.key:setLeafBase(state, -key_value.weights[value], true)
      end
    end
  end
  print("building keys...")
  for _, key in ipairs(key_value.keys) do
    self:buildMap(key_value.map[key], key)
  end
  return self
end
function Dict:buildMap(map, key)
  if not map or not map[1] then return end
  local key_state = self.key:insert(Datrie.INITIAL_STATE, { (key .. '\t'):byte(1, -1) })
  local value_dict = assert(self.origin_dict and self.origin_dict.key or self.value)
  for i, value in ipairs(map) do -- NOTE: i 的处理过程应同 KeyValueSet:build
    local value_state = assert(value_dict:walk(value), ("Value '%s' not found"):format(value))
    local state = self.key:insertByte(key_state, (i - 1) % 0xff)
    state = self.key:setLeafBase(state, -value_state, true)
    if i % 0xff == 0 then
      key_state = self.key:insertByte(key_state, 0xff)
    end
  end
end
function Dict:push(key, value)
  if not self:isLoaded() then self:load() end
  local value_state = self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  local key_state = self.key:insert(Datrie.INITIAL_STATE, { (key .. '\t'):byte(1, -1) })
  local leaf_byte = 0
  while true do
    local leaf_state, byte = self.key:getSiblingChild(key_state, true, leaf_byte)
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
function Dict:dump(filename, need_compress)
  if not self:isLoaded() then self:load() end
  local file = io.open(filename or "trie.bin", "wb")
  if file == nil then return self end
  local flags, data_size_trie_num = 0, 0x40
  local header = "DA\x00\x03U8"
  local origin_dict_hash
  if self.origin_dict then
    data_size_trie_num = data_size_trie_num + 1
    flags = flags + 2
    origin_dict_hash = assert(self.origin_dict.hash, "Missing origin dict hash, the origin dict may be not built.")
  else
    data_size_trie_num = data_size_trie_num + 2
  end
  if need_compress then
    flags = flags + 16
  end
  header = header .. string.char(data_size_trie_num, flags)
  print("counting hash while writing to file...")
  local writer = HasherWriter(XXH64(), file)
  writer:write(header)
  writer:write(("\x00"):rep(8))
  if origin_dict_hash then
    writer:write(origin_dict_hash:hexBE())
  end
  self.key:dump(writer, need_compress)
  if not self.origin_dict then
    self.value:dump(writer, need_compress)
  end
  writer:write(TAIL)
  self.hash = writer:close()
  print(("Dumped to %s with <%s>!"):format(filename, self.hash))
  return self
end
function Dict:convert(filename)
  _ = filename
end
local DictIter = Class()
function DictIter:init(dict, root_state)
  self.dict, self.bytes = dict, {}
  self.root_state, self.current_state = root_state, root_state
  self.ptr = 0
end
function DictIter:reroot(root_state)
  self.root_state = root_state
  self.current_state = root_state
  self.bytes = {}
  self.ptr = 0
  return self
end
function DictIter:move(byte, kept_root)
  if not self.dict:isLoaded() then self.dict:load() end
  self.ptr = 0
  if self.current_state == nil then return self end
  self.current_state = self.dict.key:step(self.current_state, byte) or kept_root
  self.root_state = self.current_state
  self.bytes = {}
  return self
end
function DictIter:next(backward)
  if not self.dict:isLoaded() then self.dict:load() end
  if self.current_state == nil then
    if self.root_state ~= nil and
      (not backward and self.ptr == 0 or backward and self.ptr > 1) then
      self.current_state = self.root_state
    else
      assert(not backward and (self.ptr > 1 or self.ptr <= 1 and self.root_state == nil)
        or backward and (self.ptr == 0 or self.ptr == 1 and self.root_state == nil))
      self.ptr = backward and 0 or math.max(self.ptr, 1)
      return
    end
  end
  self.ptr = self.ptr + (backward and -1 or 1)
  repeat
    local next_state, new_byte = self.dict.key:getSiblingChild(self.current_state, true, nil, backward)
    if next_state and new_byte then
      table.insert(self.bytes, new_byte)
      self.current_state = next_state
    else
      if not self.bytes[1] then self.current_state = nil end
      while self.bytes[1] do
        local current_byte = table.remove(self.bytes)
        local parent_state = assert(self.dict.key:getCheck(self.current_state), "Invalid state")
        local sibling_state, sibling_byte = self.dict.key:getSiblingChild(parent_state, true, current_byte + (backward and -1 or 1), backward)
        if sibling_state then
          table.insert(self.bytes, sibling_byte)
          self.current_state = sibling_state
          break
        else
          self.current_state = parent_state ~= self.root_state and parent_state or nil
        end
      end
    end
  until self.current_state == nil or self.dict.key:isLeaf(self.current_state)
  return self.current_state
end
function DictIter:seek(offset)
  local diff = math.abs(self.ptr - offset)
  if offset < diff then
    self:reset():skip(offset)
  else
    self:skip(diff, offset < self.ptr)
  end
end
function DictIter:skip(n, backward)
  for _ = 1, n do
    if self:next(backward) == nil then break end
  end
  return self
end
function DictIter:getPtr()
  return self.ptr
end
function DictIter:peek()
  return self.current_state
end
function DictIter:isConsumed()
  return self.current_state == nil and self.ptr > 0
end
function DictIter:reset()
  self.current_state = self.root_state
  self.bytes = {}
  self.ptr = 0
  return self
end
function DictIter:getCurrentComment()
  local bytes = self.bytes
  if self.dict.origin_dict then
    if not self.dict:isLoaded() then self.dict:load() end
    local value_state = self.dict.key:getBase(self:peek())
    bytes = self.dict.origin_dict.key:getValue(value_state)
  end
  local comment = string.char(unpack(bytes)):match("[^\t]*\t")
  return comment and #comment > 1 and comment:sub(1, -2) or nil
end
function DictIter:lookup(input)
  if not self.dict:isLoaded() then self.dict:load() end
  return self.dict.key:walk(input)
end
function DictIter:stepKey(state, byte)
  if not self.dict:isLoaded() then self.dict:load() end
  return self.dict.key:step(state, byte)
end
function DictIter:getFirstChild(state)
  if not self.dict:isLoaded() then self.dict:load() end
  if state == nil or self.dict.key:isSpare(state) then return nil end
  while state and not self.dict.key:isLeaf(state) do
    state = self.dict.key:getSiblingChild(state, true)
  end
  return state
end
function DictIter:getValue(state)
  if not self.dict:isLoaded() then self.dict:load() end
  local id = self.dict.key:getBase(state)
  if self.dict.origin_dict then
    id = self.dict.origin_dict.key:getBase(id)
  end
  return string.char(unpack(self.dict.value:getValue(id)))
end
function DictIter:getWeight(state)
  if not self.dict:isLoaded() then self.dict:load() end
  state = self:getFirstChild(state)
  local id = state and self.dict.key:getBase(state)
  local weight_state = id and self.dict.value:step(id, 9) -- '\t'
  return weight_state and assert(self.dict.value:getBase(weight_state)) or 5000000
end
local KeyValueSet = Class({ K = 65536 })
function KeyValueSet:init(opts, origin_set)
  self.keys = {}
  self.values = {}
  self.weights = {}
  self.map = {}
  self.encoder_map = {}
  self.reverse_map = {}
  self.reverse_value = {}
  self.opts = opts or {}
  self.origin_set = origin_set
  self.has_weights = false
end
function KeyValueSet:updateReverse(key, value)
  local key_len = #key
  if Utf8.strLen(value) == 1 and key_len >= 3
    and (not self.encoder_map[value] or #self.encoder_map[value] < key_len) then
      self.encoder_map[value] = key
  end
end
function KeyValueSet:encode(word)
  local codes = {}
  for _, ch in Utf8.readStr(word) do
    local code = self.encoder_map[ch]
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
local function getColumns(iter, order)
  local columns = {}
  for _, name in ipairs(order) do
    columns[name] = iter()
  end
  return columns.text, columns.code, columns.weight, columns.stem, columns.other
end
function KeyValueSet:pushLine(line, opts)
  local text, code, weight, stem, other = getColumns(line:gmatch("[^\t]+"), opts.columns)
  _ = other -- TODO: 其他
  if self.origin_set and not self.origin_set.reverse_map[text] then return end
  if text == nil or code == nil then
    if text ~= nil and opts.auto_encode then
      self:push(self:encode(text), text)
    else return
    end
  elseif opts.algebra then
    local codes = { code }
    for _, algebra in ipairs(opts.algebra) do
      for _ = 1, #codes do
        local c = table.remove(codes, 1)
        local new_code1, new_code2 = algebra(c)
        table.insert(codes, new_code1)
        table.insert(codes, new_code2)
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
  if not self.weights[text] then
    weight = tonumber(weight)
    self.weights[text] = weight and math.floor(weight * opts.initial_quality)
  end
end
function KeyValueSet:loadOpts(opts)
  opts = opts or {}
  for k, v in pairs(self.opts) do
    opts[k] = opts[k] or v
  end
  opts.columns = opts.columns or { "code", "text" }
  opts.initial_quality = opts.initial_quality or 1
  return opts
end
function KeyValueSet:load(filename, opts)
  opts = self:loadOpts(opts)
  local skipped_head = not opts.read_from
  for line in io.lines(filename) do
    if not skipped_head then
      skipped_head = line == opts.read_from
    elseif line:match("^#") then
    else self:pushLine(line, opts)
    end
  end
  return self
end
function KeyValueSet:push(key, value)
  self.map[key] = self.map[key] or {}
  if not self.origin_set then
    table.insert(self.map[key], value)
    table.insert(self.values, value)
  else
    local reverse_keys = assert(self.origin_set.reverse_map[value])
    for _, reverse_key in ipairs(reverse_keys) do
      table.insert(self.map[key], reverse_key)
      if self.opts.by_weight then
        self.reverse_value[reverse_key] = value
      end
    end
  end
  table.insert(self.keys, key)
  return self
end
function KeyValueSet:handleWeight()
  local total_weight = 0
  for _, weight in pairs(self.weights) do
    total_weight = total_weight + weight + 1
  end
  if total_weight > 0 then
    for _, value in ipairs(self.values) do
      assert(self.weights[value], value)
    end
    if self.opts.by_weight then
      local cmp = self.origin_set and
                  function (a, b)
                    return (self.weights[self.reverse_value[a]] or 0) < (self.weights[self.reverse_value[b]] or 0)
                  end
                  or
                  function(a, b)
                    return (self.weights[a] or 0) < (self.weights[b] or 0)
                  end
      for _, map in pairs(self.map) do
        stableSort(map, cmp)
      end
    end
    print("total weights:", total_weight)
    for i, weight in pairs(self.weights) do
      self.weights[i] = math.floor(-self.K * math.log((weight + 1) / total_weight, 2))
    end
    self.has_weights = true
  end
end
function KeyValueSet:build()
  sortAndUniquifyTable(self.keys)
  sortAndUniquifyTable(self.values)
  self:handleWeight()
  if self.opts.common_charset then
    local set = {}
    for line in io.lines(self.opts.common_charset) do
      set[line] = true
    end
    for _, tbl in pairs(self.map) do
      postponeUncommonWord(tbl, set)
    end
  end
  for _, key in ipairs(self.keys) do
    local map, value_set = {}, {}
    for _, value in ipairs(self.map[key] or {}) do
      if not value_set[value] then
        value_set[value] = true
        table.insert(map, value)
      end
    end
    self.map[key] = map
  end
  if not self.origin_set then
    for _, key in ipairs(self.keys) do
      for i, value in ipairs(self.map[key] or {}) do -- NOTE: i 的处理过程同 buildMap
        self.reverse_map[value] = self.reverse_map[value] or {}
        table.insert(self.reverse_map[value], ("%s\t%s%s"):format(key, string.char(0xff):rep(math.floor((i - 1) / 0xff)), string.char((i - 1) % 0xff)))
      end
    end
  end
  return self
end
local DictTools = {}
function DictTools.loadSet(dicts, opts, origin_set)
  local set = KeyValueSet(opts, origin_set)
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
  return set
end
function DictTools.buildWith(filename, dicts, opts, reverse_opts)
  local set = DictTools.loadSet(dicts, opts)
  local origin_dict = Dict("w"):build(set:build()):dump(filename, opts and opts.compress)
  if not reverse_opts then return end
  print("Building Reverse Lookup Dict...")
  local reverse_set = DictTools.loadSet(reverse_opts.dicts, reverse_opts.opts, set)
  Dict("w", nil, origin_dict)
    :build(reverse_set:build())
    :dump(reverse_opts.filename, reverse_opts.opts and reverse_opts.opts.compress)
end
function DictTools.xform(pattern, repl)
  return function(code)
    return code:gsub(pattern, repl), nil
  end
end
function DictTools.derive(pattern, repl)
  return function(code)
    local new_code = code:gsub(pattern, repl)
    return code, new_code ~= code and new_code or nil
  end
end
function DictTools.xlit(pattern, repl)
  local map, repl_iter = {}, repl:gmatch(".")
  for char in pattern:gmatch(".") do
    map[char] = repl_iter()
  end
  return function(code)
    for p, r in pairs(map) do
      code = code:gsub(p, r)
    end
    return code, nil
  end
end
function DictTools.erase(pattern)
  return function(code)
    return not code:match(pattern) and code or nil, nil
  end
end
local function NewCandidate(text, comment, getTextFunc)
  return {
    text = text or "",
    comment = comment,
    getText = getTextFunc or function(self)
      return self.text
    end,
  }
end
local SimpleTranslation = Class()
function SimpleTranslation:init(cand)
  self.candidate = cand
end
function SimpleTranslation:refine(byte)
  self.candidate:reset():move(byte)
end
function SimpleTranslation:next()
  local state = self.candidate:next()
  if state == nil then return false end
  return true
end
function SimpleTranslation:peek()
  local state = self.candidate:peek()
  local comment = self.candidate:getCurrentComment()
  return NewCandidate(state, comment, function(cand)
    return self.candidate:getValue(cand.text)
  end)
end
function SimpleTranslation:isConsumed()
  return self.candidate:isConsumed()
end
function SimpleTranslation:seekCandidate(offset)
  self.candidate:seek(offset)
end
local ComplexTranslation = Class()
function ComplexTranslation:init(cands)
  self.candidates = cands
  self.anchor = 1
end
function ComplexTranslation:refine(byte)
  for _, cand in ipairs(self.candidates) do
    cand:reset():move(byte)
  end
  self.anchor = 1
end
function ComplexTranslation:next()
  local state
  while state == nil and self.anchor <= #self.candidates do
    state = self.candidates[self.anchor]:next()
    if state == nil then self.anchor = self.anchor + 1 end
  end
  return state ~= nil
end
function ComplexTranslation:peek()
  local anchor = self.anchor
  local state = self.candidates[anchor]:peek()
  local comment = self.candidates[anchor]:getCurrentComment()
  return NewCandidate(state, comment, function(cand)
    return self.candidates[anchor]:getValue(cand.text)
  end)
end
function ComplexTranslation:isConsumed()
  return self.anchor > #self.candidates
    or self.anchor == #self.candidates
    and self.candidates[self.anchor]:isConsumed()
end
function ComplexTranslation:seekCandidate(offset)
  local of, sign, anchor = offset, false, self.anchor
  for i, cand in ipairs(self.candidates) do
    if i > anchor then break end
    if of > 0 and not sign then
      local new_of = of - cand:getPtr() + 1
      if cand:isConsumed() and new_of >= 0 then
        of = new_of
        goto continue
      end
    end
    self.anchor = sign and self.anchor or i
    sign = true
    if sign or of == 0 then cand:reset() end
    ::continue::
  end
  while of > 0 do
    local cand = self.candidates[self.anchor]
    cand:seek(of)
    local is_consumed = cand:isConsumed() and 1 or 0
    of = of - (cand:getPtr() - is_consumed)
    self.anchor = self.anchor + is_consumed
  end
end
local ScriptTranslation = Class({}, SimpleTranslation)
function ScriptTranslation:init(cand, input)
  self.candidate = cand
  self.separation = {}
  self.to_update = {}
  self.abbre = false
  self.ptr = 0
  for i = 1, #input do
    self:updateSeparation(input:byte(i))
  end
  local head_separation = self.separation[1]
  local state = head_separation and #head_separation > 0
                and head_separation[#head_separation][2] or Dict.INITIAL_KEY
  self.candidate:reroot(state)
end
function ScriptTranslation:updateSeparation(new_byte)
  local len = #self.separation + 1
  local new_to_update = {}
  table.insert(self.to_update, 1, {len, Dict.INITIAL_KEY})
  self.separation[len] = { [0] = new_byte }
  for _, p in ipairs(self.to_update) do
    local i = p[1]
    local node = self.candidate:stepKey(p[2], new_byte)
    if node then
      table.insert(new_to_update, {i, node})
      node = self.abbre and node or self.candidate:stepKey(node, 9)
      if node then -- '\t'
        table.insert(self.separation[i], {len, node})
      end
    end
  end
  self.to_update = new_to_update
end
function ScriptTranslation:getOptimalSeparation()
  local optimal_tail = {{0}}
  local last_tail
  for i, separation in ipairs(self.separation) do
    if optimal_tail[i] then
      for _, pair in ipairs(separation) do
        local tail, state = pair[1], pair[2]
        local weight = self.candidate:getWeight(state)
        local partial_weight = weight + optimal_tail[i][1]
        if not optimal_tail[tail + 1] then
          optimal_tail[tail + 1] = {partial_weight, i}
          last_tail = math.max(last_tail or 0, tail + 1)
        elseif partial_weight <= optimal_tail[tail + 1][1] then
          optimal_tail[tail + 1][1] = partial_weight
          optimal_tail[tail + 1][2] = i
        end
      end
    end
  end
  local result = { (not last_tail or last_tail <= #self.separation) and #self.separation or nil }
  while last_tail and last_tail > 0 do
    table.insert(result, 1, last_tail - 1)
    last_tail = optimal_tail[last_tail][2]
  end
  if result[1] ~= 0 then table.insert(result, 1, 0) end
  return result
end
function ScriptTranslation:getFirstCandidate()
  local optimal_separation = self:getOptimalSeparation()
  local cur_sep_idx = 2
  local components = {}
  local node, current_tail
  for i, separation in ipairs(self.separation) do
    node = node or Dict.INITIAL_KEY
    current_tail = current_tail or optimal_separation[cur_sep_idx]
    node = self.candidate:stepKey(node, separation[0]) ---@type integer? 可能无匹配项（如 fi）
    if i == current_tail then
      node = node and self.candidate:getFirstChild(
        self.candidate:stepKey(node, 9) -- '\t'
        or node
      )
      if node then
        table.insert(components, self.candidate:getValue(node))
      end
      node = nil
      current_tail = nil
      cur_sep_idx = cur_sep_idx + 1
    end
  end
  return table.concat(components)
end
function ScriptTranslation:next()
  self.ptr = self.ptr + 1
  if self.ptr == 1 then
    return true
  end
  return self.super.next(self)
end
function ScriptTranslation:refine(byte)
  self.ptr = 0
  self:updateSeparation(byte)
  local head_separation = self.separation[1]
  local kept_state = head_separation and #head_separation > 0
                      and head_separation[#head_separation][2] or nil
  self.candidate:reset():move(byte, kept_state)
end
function ScriptTranslation:peek()
  local ptr = self.ptr
  local state = ptr > 1 and self.candidate:peek()
  local comment = ptr > 1 and self.candidate:getCurrentComment() or "~"
  return NewCandidate(state, comment, function(cand)
    if ptr == 1 then
      return self:getFirstCandidate()
    else
      return self.candidate:getValue(cand.text)
    end
  end)
end
function ScriptTranslation:isConsumed()
  return self.ptr >= 1 and self.super.isConsumed(self)
end
function ScriptTranslation:seekCandidate(offset)
  self.ptr = offset
  self.super.seekCandidate(self, offset - 1)
end
local MacroTranslation = Class()
function MacroTranslation:init(macros)
  self.macros, self.cur_id = macros or {}, 0
end
function MacroTranslation:refine(byte)
  _ = byte
end
function MacroTranslation:next()
  if self.cur_id > #self.macros then return false end
  self.cur_id = self.cur_id + 1
  return true
end
function MacroTranslation:peek()
  return self.macros[self.cur_id]
end
function MacroTranslation:isConsumed()
  return self.cur_id > #self.macros
end
function MacroTranslation:seekCandidate(offset)
  self.cur_id = offset
end
local DictManagerFactory = Class({ dict_pool = {}, dict_ref_counters = {} })
function DictManagerFactory:create(db_mode, dict_path)
  if not (db_mode and dict_path) then return end
  local file = assert(io.open(dict_path, "rb") or io.tmpfile(), "Cannot open tmpfile")
  local meta_info = DictMetaInfo(file:read((HEADER_SIZE + 2) * 4))
  file:close()
  local dict = self.dict_pool[meta_info.hash]
  if dict then
    self.dict_ref_counters[meta_info.hash] = self.dict_ref_counters[meta_info.hash] + 1
    return dict
  end
  if meta_info.flag_rev then
    local origin_dict = self.dict_pool[meta_info.origin_hash]
    assert(origin_dict, "Origin dict not loaded")
    dict = Dict(db_mode, dict_path, origin_dict, meta_info)
    self.dict_ref_counters[meta_info.origin_hash] = self.dict_ref_counters[meta_info.origin_hash] + 1
  else
    dict = Dict(db_mode, dict_path, nil, meta_info)
  end
  self.dict_pool[meta_info.hash] = dict
  self.dict_ref_counters[meta_info.hash] = 1
  return dict
end
function DictManagerFactory:close(dict_hash)
  if self.dict_ref_counters[dict_hash] <= 0 then return end
  self.dict_ref_counters[dict_hash] = self.dict_ref_counters[dict_hash] - 1
  if self.dict_ref_counters[dict_hash] <= 0 then
    self.dict_pool[dict_hash]:close()
  end
  local origin_hash = self.dict_pool[dict_hash].meta_info.origin_hash
  if origin_hash then
    if self.dict_ref_counters[origin_hash] <= 0 then return end
    assert(self.dict_ref_counters[origin_hash] > 0, "Released origin dict before the release of its reverse lookup dict")
    DictManagerFactory:close(origin_hash)
  end
end
local DictManager = Class()
function DictManager:init(dicts)
  self.dicts = dicts
  self.single_dict = #dicts == 1
end
function DictManager:close()
  for _, dict in ipairs(self.dicts) do
    DictManagerFactory:close(dict.meta_info.hash)
  end
end
function DictManager:getTranslation(input)
  if self.single_dict then
    local candidate = DictIter(self.dicts[1])
    local state = candidate:lookup(input)
    if state == nil then return SimpleTranslation(candidate) end
    candidate:reroot(state)
    return SimpleTranslation(candidate)
  else
    local cands = {}
    for _, dict in ipairs(self.dicts) do
      local cand = DictIter(dict)
      cand:reroot(cand:lookup(input))
      table.insert(cands, cand)
    end
    return ComplexTranslation(cands)
  end
end
local ScriptDictManager = Class({}, DictManager)
function ScriptDictManager:getTranslation(input)
  local candidate = DictIter(self.dicts[1])
  return ScriptTranslation(candidate, input)
end
local function parseMacroCommand(input)
  local iter = input:gmatch("[^/]+")
  local cmd, args = iter(), {}
  while true do
    local arg = iter()
    if not arg then break end
    table.insert(args, arg)
  end
  return cmd, args
end
local MacroDict = Class()
function MacroDict:init(macros)
  self.macros = macros or {}
  self.anchor, self.hijack = 1, true
end
function MacroDict:getTranslation(input, ctx)
  local cmd, args = parseMacroCommand(input)
  local macros = self.macros[cmd]
  local candidates = {}
  if macros then
    self.hijack = false
    for i, macro in ipairs(macros) do
      candidates[i] = macro:display(ctx, args)
      self.hijack = macro.hijack or self.hijack
    end
    self.command = { macros = macros, args = args }
  else self.command = nil
  end
  return MacroTranslation(candidates)
end
function MacroDict:reset()
  self.hijack, self.anchor, self.command = true, 1, nil
end
local SwitchMacro = Class({ catagory = "switch" })
function SwitchMacro:init(switch)
  self.switch = switch
end
function SwitchMacro:display(ctx, _)
  if ctx.switches[self.switch] ~= nil then
    return NewCandidate(self, tostring(ctx.switches[self.switch]), function (cand)
      return cand.text.switch
    end)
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
local EvalMacro = Class({ catagory = "eval" })
function EvalMacro:init(expr, hijack)
  self.expr, self.hijack = expr, hijack
end
function EvalMacro:display(_, args)
  return NewCandidate(self, self.catagory, function(cand)
    return cand.text.expr(args)
  end)
end
function EvalMacro:trigger(ctx, args)
  ctx.composition.output = tostring(self.expr(args))
  return true
end
local State = Class()
function State:getProcessor(input) _ = input end
function State:get_ascii_composer(ctx, input)
  if input == KeyCode.Shift then return { 'toggle' }
  elseif ctx.switches.ascii_mode then return { 'normalProcess' }
  elseif not ctx.composition:isComposing() then
    if input >= '0' and input <= '9' then return { 'number' }
    elseif input == 'z' then return { 'lookup' }
    elseif input >= 'a' and input <= 'z' then return { 'letter' }
    elseif input >= 'A' and input <= 'Z' then return { 'english' }
    elseif input == '/' then return { 'toMacro' }
    elseif input >= '!' and input <= '~' then return { 'punct' }
    end
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input == KeyCode.Cr then return { 'enter' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  end
end
function State:process(ctx, input)
  local func = State:get_ascii_composer(ctx, input) or self:getProcessor(input) or {}
  local f = func[1] and self[func[1]] or self.normalProcess
  return f(self, ctx, func.params or input)
end
local EmptyState = Class({}, State)
local ChineseState = Class({ alphabet = Matcher('abcdefghijklmnopqrstuvwxy') }, State)
local MacroState = Class({}, State)
local NumberState = Class({ alphabet = Matcher('0123456789.:') }, State)
local EnglishState = Class({ alphabet = Matcher("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/'._-") }, ChineseState)
local ReverseLookupState = Class({}, ChineseState)
function State:loadCandidate(ctx)
  if self.db then
    ctx.composition:renewCandidate(ctx, ctx.composition.input, self.db)
  end
end
function State:normalProcess(ctx, input)
  ctx.composition.output = nil
  return self:clear(ctx, input)
end
function State:clear(ctx, _)
  ctx.composition.confirm = true
  ctx.composition:reset()
  return EmptyState
end
function State:toggle(ctx, input)
  ctx:toggle()
  return self:clear(ctx, input)
end
function State:backspace(ctx, input)
  if ctx.composition:backspace() then
    self:loadCandidate(ctx)
    return self
  else return self:clear(ctx, input)
  end
end
function State:navigate(ctx, input)
  ctx.composition:navigate(ctx, input and input.is_forward, self.db)
  return self
end
function State:enter(ctx, input)
  ctx.composition.output = ctx.composition.input
  return self:clear(ctx, input)
end
function State:punct(ctx, input)
  local punct = ctx.punct
  ctx.composition.confirm = true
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
function EmptyState:letter(ctx, input)
  return ChineseState:letter(ctx, input)
end
function EmptyState:number(ctx, input)
  return NumberState:number(ctx, input)
end
function EmptyState:english(ctx, input)
  return EnglishState:letter(ctx, input)
end
function EmptyState:toMacro(ctx, input)
  return MacroState:slash(ctx, input)
end
function EmptyState:lookup(ctx, input)
  return ReverseLookupState:letter(ctx, input)
end
function ChineseState:init(schema)
  local Manager = schema.enable_sentence and ScriptDictManager or DictManager
  local dicts = {}
  for i, dict in ipairs(schema.dicts or {schema}) do
    dicts[i] = DictManagerFactory:create(dict.db_mode, dict.db_path)
  end
  self.db = Manager(dicts)
  self.max_code_len = schema.max_code_len or 0
  self.preedit_format = schema.preedit_format
  self.alphabet = schema.alphabet and Matcher(schema.alphabet) or self.alphabet
end
function ChineseState:getProcessor(input)
  if self.alphabet:match(input) then return { 'letter' }
  elseif input >= '0' and input <= '9' then return { 'select', params = { id = input - '0' } }
  elseif input == ' ' then return { 'select' }
  elseif input == ';' then return { 'select', params = { id = 2 } }
  elseif input == '\'' then return { 'select', params = { id = 3 } }
  elseif input == KeyCode.Tab then return { 'select', params = { id = 4 } }
  elseif input == '[' then return { 'page', params = { is_up = false } }
  elseif input == ']' then return { 'page', params = { is_up = true } }
  elseif input >= '!' and input <= '~' then return { 'redirect' }
  end
end
function ChineseState:refineCandidate(ctx, input)
  ctx.composition:refineCandidate(ctx, input:byte(1))
end
function ChineseState:letter(ctx, input)
  local composition = ctx.composition
  if self.max_code_len > 0 and #composition.input >= self.max_code_len then
    self:select(ctx, { keep = true })
  end
  local is_composing = composition:isComposing()
  composition.preedit_format = self.preedit_format or {}
  composition.page_offset = 0
  composition.selected_candidate = 1
  composition:pushInput(input)
  if is_composing then self:refineCandidate(ctx, input)
  else self:loadCandidate(ctx)
  end
  return self
end
function ChineseState:redirect(ctx, input)
  self:select(ctx, input)
  return EmptyState:process(ctx, input)
end
function ChineseState:select(ctx, input)
  local selected_cand = ctx.composition:getCandidate(input and input.id)
  if selected_cand == nil then
    if ctx.switches.ignore_mismatch then selected_cand = NewCandidate("")
    elseif input and input.keep then return self
    else selected_cand = NewCandidate(ctx.composition.input)
    end
  end
  ctx:appendOutput(selected_cand:getText())
  return self:clear(ctx, input)
end
function ChineseState:page(ctx, input)
  ctx.composition:page(ctx, not input or input.is_up)
  return self
end
function MacroState:init(macros_set)
  self.db = MacroDict(macros_set)
end
function MacroState:getProcessor(input)
  if input == '/' then return { 'slash' }
  elseif input == ' ' then return { 'confirm' }
  elseif not self.db.hijack and input >= '1' and input <= '9' then return { 'confirm', params = { id = input - '0' } }
  elseif input >= '!' and input <= '~' then return { 'letter' }
  end
end
function MacroState:clear(ctx, input)
  self.db:reset()
  return State:clear(ctx, input)
end
function MacroState:slash(ctx, input)
  if ctx.composition.input == '/' or not self.db.hijack then
    self:clear(ctx, input)
    return State:punct(ctx, input)
  else return self:letter(ctx, input) -- 含初始输入的情况，即输入为空
  end
end
function MacroState:letter(ctx, input)
  ctx.composition:pushInput(input)
  self:loadCandidate(ctx)
  return MacroState
end
function MacroState:confirm(ctx, input)
  local id = input and input.id or ctx.composition.selected_candidate
  local command = ctx.composition:getCandidate(input and input.id)
  if command then
    command = command.text
    if command:trigger(ctx, self.db.command.args) then
      return self:clear(ctx, input)
    else
      ctx.composition.display[id] = command:display(ctx, self.db.command.args)
    end
  elseif not ctx.switches.ignore_mismatch then
    ctx:appendOutput(ctx.composition.input)
    return self:clear(ctx, input)
  end
  return MacroState
end
function NumberState:getProcessor(input)
  if self.alphabet:match(input) then return { 'number' }
  elseif input == ' ' then return { 'enter' }
  end
end
function NumberState:number(ctx, input)
  ctx.composition:pushInput(input)
  return NumberState
end
function NumberState:normalProcess(ctx, input)
  self:enter(ctx, input)
  return EmptyState:process(ctx, input)
end
function EnglishState:refineCandidate(ctx, input)
  ctx.composition:refineCandidate(ctx, input:lower():byte(1))
end
function EnglishState:loadCandidate(ctx)
  ctx.composition:renewCandidate(ctx, ctx.composition.input:lower(), self.db)
end
function ReverseLookupState:loadCandidate(ctx)
  ctx.composition:renewCandidate(ctx, ctx.composition.input:sub(2), self.db)
end
local Composition = Class()
function Composition:init()
  self.input = ''
  self.selected_candidate = 1
  self.display = {}
  self.output = ''
  self.confirm = false
  self.page_offset = 0
  self.preedit_format = {}
  self.translation = nil
end
function Composition:resetOutput()
  self.output, self.confirm = '', false
end
function Composition:reset()
  self.input, self.selected_candidate = '', 1
  self.page_offset = 0
  self.preedit_format = {}
  for k = 1, #self.display do self.display[k] = nil end
  self.translation = nil
end
function Composition:isComposing()
  return self.input ~= ''
end
function Composition:renewCandidate(ctx, input, db)
  self.translation = db:getTranslation(input, ctx)
  self:loadCandidate(ctx)
end
function Composition:refineCandidate(ctx, byte)
  self.translation:refine(byte)
  self:loadCandidate(ctx)
end
function Composition:loadCandidate(ctx)
  self.display = {}
  for i = 1, ctx.page_size do
    if not self.translation:next() then break end
    self.display[i] = self.translation:peek()
  end
end
function Composition:pushInput(input)
  self.input = self.input .. input
end
function Composition:getSelectedCandidateId()
  return self.selected_candidate > #self.display and #self.display or self.selected_candidate
end
function Composition:getInput()
  local input = self.input
  for _, algebra in ipairs(self.preedit_format) do
    input = algebra(input)
  end
  return input
end
function Composition:getCandidate(idx)
  return not idx and self.display[self:getSelectedCandidateId()] or self.display[idx]
end
function Composition:backspace()
  if #self.input > 1 then
    self.page_offset = 0
    self.input = self.input:sub(1, -2)
    self.selected_candidate = 1
    return true
  end
  return false
end
function Composition:navigate(ctx, is_forward, dict)
  local display_len = #self.display
  if is_forward then
    if self.selected_candidate < display_len then
      self.selected_candidate = self.selected_candidate + 1
    elseif dict and self:page(ctx, true) then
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
    elseif dict and self:page(ctx, false) then
      self.selected_candidate = #self.display
    end
  end
end
function Composition:page(ctx, is_up)
  if is_up and not self.translation:isConsumed() then
    self.page_offset = self.page_offset + ctx.page_size
  elseif not is_up and self.page_offset > 0 then
    self.page_offset = self.page_offset - ctx.page_size
    self.translation:seekCandidate(self.page_offset)
  else return false
  end
  self:loadCandidate(ctx)
  return true
end
local Context = Class()
function Context:init(user_config)
  ChineseState:init(user_config.zh or {})
  EnglishState:init(user_config.en or {})
  MacroState:init(user_config.macros or {})
  ReverseLookupState:init(user_config.reverse_lookup or {})
  self.punc_state = {}
  self.punct = {  -- punct should include as much as keys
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
    for k, v in pairs(self.punct) do
      self.punct[k] = user_punct[k] or v
    end
  end
  self.switches = {
    ignore_mismatch = false,
    ascii_punct = false,
    ascii_mode = true,
  }
  if user_config and user_config.switches then
    local user_switches = user_config.switches
    for k, _ in pairs(self.switches) do
      if user_switches[k] ~= nil then
        self.switches[k] = user_switches[k]
      end
    end
  end
  self.toggle_event = user_config and user_config.toggle_event or {}
  self.page_size = user_config and user_config.page_size or 5
  self.composition = Composition()
end
function Context:toggle()
  self.switches.ascii_mode = not self.switches.ascii_mode
  for _, event in ipairs(self.toggle_event) do event() end
end
function Context:appendOutput(output)
  self.composition.output = self.composition.output .. output
end
function Context:close()
  ReverseLookupState.db:close()
  EnglishState.db:close()
  ChineseState.db:close()
end
local Engine = Class()
function Engine:init(user_config)
  self.state = EmptyState
  self.context = Context(user_config)
end
function Engine:close()
  self.context:close()
end
function Engine:processKey(input)
  self.context.composition:resetOutput()
  self.state = self.state:process(self.context, input)
end
function Engine:getContext()
  return self.context.composition
end
function Engine:getMode()
  return self.context.switches.ascii_mode and "En" or "中"
end
function Engine.newWord(key, value)
  _ = key -- ChineseState.db:push(key, value)
  _ = value -- ChineseState.db:dump("test.bin")
end
if vim.uv.thread_getname(vim.uv.thread_self()) == 'nvim' and (arg[1] or not vim.fn) then
  if #arg >= 3 and ("dump"):match(arg[1]) then
    print("building key-value set...")
    DictTools.buildWith(arg[2], arg[3])
  elseif arg[2] and ("translate"):match(arg[1]) then
    local im = Engine({
      zh = {db_path = arg[3] or "db/zh.bin", db_mode="f", max_code_len = 4},
      en = {db_path = arg[4] or "db/en.bin", db_mode="f"},
      reverse_lookup = {db_path = arg[5] or "db/py.bin", db_mode="f"},
      switches = {ascii_mode = false},
    })
    local composition, result = im:getContext(), ""
    for ch in arg[2]:gmatch(".") do
      im:processKey(ch)
      if composition.confirm then
        result = result .. (composition.output or ch)
      end
    end
    local display = composition.display
    if #display == 0 then print(result) end
    for _, cand in ipairs(display) do
      print(result .. cand:getText())
    end
  end
end
local uv = vim.uv
local M = { buf_id = 0, win_id = 0, buildDict = DictTools.buildWith, newWord = Engine.newWord, dt = DictTools }
local config = {
  page_size = 5,
  zh = {
    db_path = vim.fn.stdpath('config') .. '/db/zh.bin',
    db_mode = 'r',
    max_code_len = 4,
  },
  en = {
    db_path = vim.fn.stdpath('config') .. '/db/en.bin',
    db_mode = 'r',
  },
  reverse_lookup = {
    db_path = vim.fn.stdpath('config') .. '/db/py.bin',
    db_mode = 'r',
    enable_sentence = false,
    preedit_format = { DictTools.xform("^z", "?") },
  },
  switches = {
    ignore_mismatch = true,
  },
  im_name = "sime", punct = {},
  macros = {
    set = {
      SwitchMacro("ascii_punct"),
      SwitchMacro("ignore_mismatch"),
    },
    a = {
      EvalMacro(function(args)
        return table.concat(args, ' ')
      end, true),
    },
    date = {
      EvalMacro(function()
        return os.date("%Y-%m-%d")
      end),
      EvalMacro(function()
        return os.date("%Y年%m月%d日")
      end),
    },
    time = {
      EvalMacro(function()
        return os.date("%H:%M:%S")
      end),
      EvalMacro(function()
        return os.date("%Y%m%d%H%M")
      end),
      EvalMacro(function()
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
  style = "minimal",
  border = "rounded",
  zindex = 1100,
}
local function isInNormalOrCommand()
  local mode = vim.fn.mode()
  return mode == "c" or mode == "n"
end
local function get_cmdline_pos()
  local cmdline = vim.fn.getcmdline()
  local columns = vim.api.nvim_get_option_value("columns", {scope = "global"})
  local cmdline_width = vim.fn.strdisplaywidth(cmdline) + 1
  return math.ceil(cmdline_width / columns), cmdline_width % columns
end
local function set_candidates_win(composition)
  if composition:isComposing() then
    local input = composition:getInput()
    buf_config.width = #input
    local selected_candidate = composition:getSelectedCandidateId()
    local lines = vim.iter(composition.display):enumerate():map(function (i, v)
      local text = (selected_candidate == i and "%d. [%s]" or "%d. %s"):format(i, v:getText())
      local comment = v.comment and (" <%s>"):format(v.comment) or ""
      local cand = text .. comment
      buf_config.width = math.max(buf_config.width, vim.fn.strdisplaywidth(cand) + 1)
      return cand
    end):totable()
    local need_to_redraw = isInNormalOrCommand()
    if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
      M.buf_id = vim.api.nvim_create_buf(false, true)
    end
    vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
    buf_config.title = input
    buf_config.height = math.max(#lines, 1)
    if need_to_redraw then
      buf_config.relative = "editor"
      buf_config.row, buf_config.col = get_cmdline_pos()
      buf_config.row = vim.api.nvim_get_option_value("lines", {scope = "global"}) - buf_config.row - (buf_config.height + 2) - 1
    else
      buf_config.relative = "cursor"
      buf_config.row = 1
      buf_config.col = 0
    end
    if selected_candidate > 0 then
      vim.hl.range(M.buf_id, vim.api.nvim_create_namespace("sime"), "SimeSelected", {selected_candidate - 1, 3}, {selected_candidate - 1, -1})
    end
    if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
      M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
    else
      vim.api.nvim_win_set_config(M.win_id, buf_config)
    end
    if need_to_redraw then
      vim.cmd.redraw()
    end
  else
    if M.win_id ~= 0 and vim.api.nvim_win_is_valid(M.win_id) then
      vim.api.nvim_win_close(M.win_id, false)
    end
    M.win_id = 0
  end
end
local function get_virt_text(composition)
  local cand = composition:getCandidate()
  return cand and (cand:getText() .. (cand.comment and ("[%s]"):format(cand.comment) or ""))
end
local function get_preedit_info(composition)
  local block_icon = "■"
  local len = #composition.display
  if len < 1 then
    return {{block_icon:rep(3), "DiagnosticVirtualTextError"}}
  elseif len == 1 then
    return {{block_icon, "DiagnosticVirtualTextOk"}}
  else
    local selected_candidate = composition:getSelectedCandidateId()
    return {{block_icon:rep(selected_candidate - 1), "DiagnosticVirtualTextWarn"},
      {block_icon, "DiagnosticVirtualTextOk"},
      {block_icon:rep(len - selected_candidate), "DiagnosticVirtualTextWarn"}}
  end
end
local function set_preedit_extmark(composition, opts)
  if composition:isComposing() then
    local virt_text = {}
    local input = composition:getInput()
    if opts.preedit_type == "preview" then
      virt_text = {{get_virt_text(composition) or input, "Comment"}}
    elseif opts.preedit_type == "preview_all" then -- TODO:
    elseif opts.preedit_type == "both" then
      virt_text = {{input, "Comment"}, {'(', "Comment"}, {get_virt_text(composition) or '', "Comment"}, {')', "Comment"}}
    elseif opts.preedit_type == "composition" then
      virt_text = {{input, "Comment"}}
    else -- if preedit_style == "none" --> virt_text = {}
    end
    table.insert(virt_text, 1, {" ", "Normal"})
    if opts.show_preedit_info then
      vim.list_extend(virt_text, get_preedit_info(composition))
    end
    local pos = vim.api.nvim_win_get_cursor(0)
    local ns = vim.api.nvim_create_namespace("sime")
    M.ext_id = vim.api.nvim_buf_set_extmark(0, ns, pos[1] - 1, pos[2], {id = M.ext_id, virt_text = virt_text, virt_text_pos = opts.preedit_style})
  elseif M.ext_id then
    vim.api.nvim_buf_del_extmark(0, vim.api.nvim_create_namespace("sime"), M.ext_id)
    M.ext_id = nil
  end
  if isInNormalOrCommand() then
    vim.cmd.redraw()
  end
end
local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    im:processKey(ch)
    local composition = im:getContext()
    vim.schedule(function()
      if config.style.show_candidates then
        set_candidates_win(composition)
      end
      if config.style.preedit_type then
        set_preedit_extmark(composition, config.style)
      end
    end)
    if composition.confirm then
      local is_termcode = not composition.output and input:match("^<")
      local output = composition.output or is_termcode and vim.api.nvim_replace_termcodes(input, true, false, true) or input
      vim.api.nvim_feedkeys(output, vim.fn.mode(), not is_termcode)
    end
  end
end
function M.mode()
  return M.im and M.im:getMode() or '><'
end
function M.toggle()
  if M.im then M.im:processKey(KeyCode.Shift) end
end
function M.setup(user_config)
  user_config = user_config or {}
  for _, event in ipairs(user_config.toggle_event and config.toggle_event or {}) do
    table.insert(user_config.toggle_event, event)
  end
  config = vim.tbl_deep_extend('force', config, user_config)
  local im = Engine(config)
  local convert = {
    ['<SPACE>'] = ' ',
    ['<ESC>'] = KeyCode.Esc, ['<C-u>'] = KeyCode.Esc, ['<CR>'] = KeyCode.Cr, ['<C-j>'] = KeyCode.Cr,
    ['<TAB>'] = KeyCode.Tab, ['<C-i>'] = KeyCode.Tab, ['<BS>'] = KeyCode.Delete, ['<C-H>'] = KeyCode.Delete,
    ['<C-n>'] = KeyCode.Down, ['<C-p>'] = KeyCode.Up, ['<Down>'] = KeyCode.Down, ['<Up>'] = KeyCode.Up,
    ['<C-b>'] = KeyCode.Left, ['<C-f>'] = KeyCode.Right, ['<Left>'] = KeyCode.Left, ['<Right>'] = KeyCode.Right,
  }
  if user_config.toggle_key then
    convert[user_config.toggle_key] = KeyCode.Shift
  end
  vim.b.keymap_name = config.im_name
  M.im = im
  vim.api.nvim_set_hl(0, "SimeSelected", {fg = "#66ccff"})
  for i = 33, 126 do -- keymap set: all puncs and letters
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
end
vim.api.nvim_create_user_command("SimeDump", function(opts)
  local function new_work(func)
    local start = uv.now()
    uv.new_work(func, function(filename)
      print(("==== %s used %fs ===="):format(filename, (uv.now() - start) / 1000))
    end):queue(opts.fargs[2], opts.fargs[1])
  end
  new_work(function(filename, dicts)
    print("Building Chinese dict...")
    require("sime").DictTools.buildWith(filename, dicts, { compress = true })
    return filename
  end)
end, { nargs = "+", complete = "file" })
vim.api.nvim_create_autocmd("VimLeavePre", {
  pattern = "*",
  callback = function()
    if M.im then M.im:close() end
  end
})
return M
