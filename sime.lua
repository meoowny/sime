#!/usr/bin/env -S nvim -ll
local bit = require "bit" -- used for signed 32 bit numbers
local ffi = require "ffi"

--- Constants --------------------------------------------------- {{{1

local HEADER_SIZE = 4
local TAIL = "TRIE"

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
  Shift = '\015',
}

--- Utils ------------------------------------------------------- {{{1

-- NOTE: 原生 bit 库中的 lshift 与 rshift 会先将 n 取余
local bnot, band, bor, bxor, lshift, rshift = bit.bnot, bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift

local function Module()
  return {}
end

---@class Object
---@field protected mt table
---@field protected super table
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

--- Bytecode Handler -------------------------------------------- {{{2

local NoopOperator = function() end
local Bytes = Module()

---@param str string
---@return integer?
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

--- UTF-8 Utils ------------------------------------------------- {{{2

local Utf8 = Module()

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

--- XXH64 Implements -------------------------------------------- {{{2

---@class Num64 : Object
---@field private hi integer
---@field private lo integer
local Num64 = Class()

---@param hi integer
---@param lo integer
---@return Num64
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

---@private
function Num64:standarlize()
  self.hi = band(self.hi, 0xffffffff)
  self.lo = band(self.lo, 0xffffffff)
  return self
end

---@private
function Num64.carry(n)
  return n > 0xffffffff and 1 or 0
end

---@private
function Num64.positive(n)
  return n % 0x100000000 -- Lua 的取模运算会直接将负数处理为正数
end

---@private
---@param n integer
---@return boolean
function Num64:hasBit(n)
  if n < 32 then return band(self.lo, lshift(1, n)) ~= 0
  elseif n < 64 then return band(self.hi, lshift(1, n - 32)) ~= 0
  else return false
  end
end

---@param other Num64
---@return Num64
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

---@param other Num64
---@return Num64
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

---@param other Num64
---@return Num64
function Num64:xor(other)
  self.hi, self.lo = bxor(self.hi, other.hi), bxor(self.lo, other.lo)
  return self
end

--- self = self xor (self >> n)
---@param n integer
---@return Num64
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

---@return Num64
function Num64:lshiftOne()
  self.hi = bor(lshift(self.hi, 1), rshift(self.lo, 31))
  self.lo = lshift(self.lo, 1)
  return self
end

---@param other Num64
---@return boolean
function Num64:__lt(other)
  self:standarlize()
  other:standarlize()
  return self.positive(self.hi) < self.positive(other.hi)
      or self.hi == other.hi
      and self.positive(self.lo) < self.positive(other.lo)
end

---@param n integer
---@return Num64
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

---@param data integer[]: size=16
---@param pos integer
---@return integer
function Num64.readUintLE(data, pos)
  return bor(
    lshift(data[pos + 0], 0),
    lshift(data[pos + 1], 8),
    lshift(data[pos + 2], 16),
    lshift(data[pos + 3], 24)
  )
end

---@param data integer[]: size=16
---@param pos integer
---@return Num64
function Num64.readU32LE(data, pos)
  return Num64(0, Num64.readUintLE(data, pos))
end

---@param data integer[]: size=32
---@param pos integer
---@return Num64
function Num64.readU64LE(data, pos)
  return Num64(Num64.readUintLE(data, pos + 4), Num64.readUintLE(data, pos))
end

---@class XXH64
---@field private seed Num64
---@field private acc Num64[]: size=4
---@field private total_len Num64
---@field private buf_ptr integer
---@field private buf integer[]: size=32
local XXH64 = Class()

local PRIME64_1 = Num64(0x9E3779B1, 0x85EBCA87)
local PRIME64_2 = Num64(0xC2B2AE3D, 0x27D4EB4F)
local PRIME64_3 = Num64(0x165667B1, 0x9E3779F9)
local PRIME64_4 = Num64(0x85EBCA77, 0xC2B2AE63)
local PRIME64_5 = Num64(0x27D4EB2F, 0x165667C5)

---@param seed Num64?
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

---@private
---@param acc Num64
---@param lane Num64
---@return Num64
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

---@private
---@param acc Num64
---@param accN Num64
---@return Num64
function XXH64.mergeAccumulator(acc, accN)
  return acc:xor(XXH64.round(Num64(0, 0), accN:clone())):mul(PRIME64_1):add(PRIME64_4)
end

---@return Num64
function XXH64:convergenceAccumulator()
  local acc = self.acc[1]:clone():rotl(1):add(self.acc[2]:clone():rotl(7))
      :add(self.acc[3]:clone():rotl(12)):add(self.acc[4]:clone():rotl(18))
  acc = XXH64.mergeAccumulator(acc, self.acc[1])
  acc = XXH64.mergeAccumulator(acc, self.acc[2])
  acc = XXH64.mergeAccumulator(acc, self.acc[3])
  acc = XXH64.mergeAccumulator(acc, self.acc[4])
  return acc
end

---@param data integer[]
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

---@return Num64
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

--- Character Matcher ------------------------------------------- {{{2

---@class Matcher
---@field private alphabet integer[]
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
  -- return self.alphabet[char / 32] & (1 << (char % 32))
end

--- Miscellaneous ----------------------------------------------- {{{2

-- TODO: 一个简单的冒泡排序，待替换为更好的稳定排序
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

local function simeDebug(...)
  local message = table.concat({...}, '\t')
  local f = io.open("ime.log", "a")
  if f then
    f:write(message, '\n')
    f:close()
  end
end

--- LRU Cache --------------------------------------------------- {{{2

---@class LRUNode : Object
---@field key any
---@field value any
---@field prev LRUNode?
---@field next LRUNode?
local LRUNode = Class()

function LRUNode.mt:__call(key, value)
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
---@field page_size integer: static const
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

--- Buffer ------------------------------------------------------ {{{2

---@class HasherWriter
---@field private ptr integer
---@field private buffer integer[]
---@field private hasher XXH64
---@field private file file*
---@field size integer: static const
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

--- Compressor -------------------------------------------------- {{{2

---@class ArrayCompressor
---@field private writer HasherWriter
---@field private buffer string
---@field private last_byte integer
---@field private count integer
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
    -- last_byte 为 nil 即为第一轮循环，在下面初始化相关变量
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

---@class ArrayDecompressor
---@field private reader file*
---@field private header string
---@field private count integer
local ArrayDecompressor = Class()

function ArrayDecompressor:init(file)
  self.reader = file
  self.count = 0
end

---@param file file*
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

--- Arrays ------------------------------------------------------ {{{1
--- Farray ------------------------------------------------------ {{{2

---@class Farray
---@field private file file*
---@field private anchor integer
---@field private length integer?
---@field private cache LRUCache
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
---@field resize fun(Farray, integer)
---@field scaleDown fun(Farray)
---@field type string: static const
---@field set fun(self):nil static const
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
  simeDebug("try get:", self.anchor + key, self.cache.page_fault_counter, self.cache.ins_counter, self.cache.page_fault_counter / self.cache.ins_counter, self.cache.size)
  return Bytes.parseInt(self.cache:check(self.anchor + key)) or 0
end

function Farray:len()
  return assert(self.length)
end

---@param writer HasherWriter|ArrayCompressor
function Farray:dump(writer)
  self.file:seek("set", (self.anchor + 1) * 4)
  writer:write(self.file:read(self.length and (self.length * 4) or "*a"))
end

--- Marray ------------------------------------------------------ {{{2

---@class Marray
---@field private arr integer[]
---@field private anchor integer?
---@field private buf_len integer?
---@field private buf string?
---@field get fun(Marray, integer): integer
---@field set fun(Marray, integer, integer)
---@field resize fun(Marray, integer)
---@field scaleDown fun(Marray)
---@field type string: static const
---@field close fun(self):nil static const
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

---@param writer HasherWriter|ArrayCompressor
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

--- Barray ------------------------------------------------------ {{{2

---@class Barray
---@field private arr ffi.cdata*
---@field private size integer
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
---@field type string: static const
---@field close fun(self):nil static const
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

---@param writer HasherWriter|ArrayCompressor
function Barray:dump(writer)
  local len = self:len()
  writer:write(Bytes.getBytesBE(len))
  for i = 1, len do
    writer:write(Bytes.getBytesBE(self.arr[i]))
  end
end

--- Sarray ------------------------------------------------------ {{{2

---@class Sarray
---@field private buf string
---@field private anchor integer
---@field private length integer?
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
---@field resize fun(Sarray, integer)
---@field scaleDown fun(Sarray)
---@field type string: static const
---@field set fun(self):nil static const
---@field close fun(self):nil static const
local Sarray = Class({ type = "Sarray", close = NoopOperator, set = NoopOperator, resize = NoopOperator, scaleDown = NoopOperator })

function Sarray:init(_, _, anchor, length, buf)
  self.buf = buf
  self.anchor = anchor
  self.length = length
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

---@param writer HasherWriter|ArrayCompressor
function Sarray:dump(writer)
  writer:write(self.buf:sub(self.anchor, self.anchor + self.length + 1))
end

--- Datrie ------------------------------------------------------ {{{1

---@class Datrie
---@field private base Farray|Marray|Sarray|Barray
---@field private check Farray|Marray|Sarray|Barray
---@field INITIAL_STATE integer: static const
---@field ROOT_CHECK integer: static const
local Datrie = Class({ INITIAL_STATE = 1, ROOT_CHECK = -2 })

---@param file file*
---@param mode? "f"|"r"|"w": default as 'f'
---@param anchor integer
---@param length integer
---@param buffer_or_cache string|LRUCache
function Datrie:init(file, mode, anchor, length, buffer_or_cache)
  local Array = mode == "r" and Sarray or mode == "w" and Marray or mode == "b" and Barray or Farray
  self.base = Array(file, { 1 }, anchor, length, buffer_or_cache)
  self.check = Array(file, { Datrie.ROOT_CHECK }, anchor + length + 1, length, buffer_or_cache)
end

function Datrie:close()
  self.base:close()
  self.check:close()
end

---@param writer HasherWriter
---@param need_compress boolean
function Datrie:dump(writer, need_compress)
  -- self:scaleDown()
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
  -- self:resize(next_state)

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
      -- self:resize(next_state)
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
      -- self:resize(new_state)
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

--- Query & Getter ---------------------------------------------- {{{2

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

--- Generic Dict ------------------------------------------------ {{{1

---@class DictMetaInfo
---@field main_version integer
---@field minor_version integer
---@field encoding_type string
---@field element_size integer
---@field trie_number integer
---@field flag_cps boolean
---@field flag_vld boolean
---@field flag_chk boolean
---@field flag_rev boolean
---@field flag_le boolean
---@field hash string
---@field origin_hash string?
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

---@class Dict
---@field protected key Datrie?
---@field protected value Datrie?
---@field private dict_path string
---@field private dict_mode "f"|"r"|"w"
---@field protected origin_dict Dict
---@field INITIAL_KEY integer: static const
---@field meta_info DictMetaInfo
---@field hash Num64
local Dict = Class({ INITIAL_KEY = Datrie.INITIAL_STATE })

---@param db_mode "f"|"r"|"w"
---@param dict_path string?
function Dict:init(db_mode, dict_path, origin_dict, meta_info)
  -- lazy loading
  self.dict_path = dict_path or "trie.bin"
  self.dict_mode = db_mode
  self.origin_dict = origin_dict
  self.meta_info = meta_info
end

--- Load, close and dump ---------------------------------------- {{{2

function Dict:isLoaded()
  return self.key and self.value
end

---@protected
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
      -- NOTE: 解压到临时文件中使用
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
    -- TODO: 反查码表无法包含权重信息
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

-- TODO: 一个不完善的用户造词，在 Engine.newWord 处调用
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
  -- TODO: Farray 与 Sarray 的 dump 逻辑似乎不完善
  self.key:dump(writer, need_compress)
  if not self.origin_dict then
    self.value:dump(writer, need_compress)
  end
  writer:write(TAIL)
  self.hash = writer:close()
  print(("Dumped to %s with <%s>!"):format(filename, self.hash))
  return self
end

-- TODO: 待优化，未被调用
function Dict:convert(filename)
  _ = filename
  -- if not self:isLoaded() then self:load() end
  -- local f = io.open(filename, "w")
  -- if not f then return end
  -- local iter = assert(self:getNewCandidate()) -- TODO: 重构后未更新
  -- iter:reroot(Datrie.INITIAL_STATE)
  -- while not iter:isConsumed() do
  --   local state = iter:next()
  --   if not state then break end
  --   local key = string.char(unpack(self.key:getValue(state))):sub(1, -3)
  --   local value = self:getValue(state)
  --   f:write(key .. '\t' .. value .. '\n')
  -- end
  -- f:close()
end

--- Dictionary Iterator ----------------------------------------- {{{1

---@class DictIter : Dict
---@field private dict Dict
---@field private chained_iters DictIter[2] : TODO
---@field private root_state integer?
---@field private current_state integer?
---@field private bytes integer[]
---@field private ptr integer: 用于说明当前位置，0 表示未开始，迭代项数加一表示已结束，其余表示迭代到第几项
---                           isConsumed 为真时，getPtr 减一即为迭代器容量
local DictIter = Class()

---@param dict Dict
---@param root_state integer?
function DictIter:init(dict, root_state)
  self.dict, self.bytes = dict, {}
  self.root_state, self.current_state = root_state, root_state
  self.ptr = 0
end

function DictIter:getPtr()
  return self.ptr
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
  simeDebug("move to:", string.char(byte), byte, string.char(unpack(self.bytes)))
  self.ptr = 0
  if self.current_state == nil then return self end
  self.current_state = self.dict.key:step(self.current_state, byte) or kept_root
  self.root_state = self.current_state
  self.bytes = {}
  return self
end

---返回正值时为一般 DATrie 索引，nil 为迭代器无后继
---负值保留，可用于表示约定候选项
---@return integer?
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
  simeDebug("next state:", self.current_state)
  return self.current_state
end

function DictIter:skip(n, backward)
  for _ = 1, n do
    if self:next(backward) == nil then break end
  end
  return self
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

--- Application layer ------------------------------------------- {{{2

function DictIter:getCurrentComment()
  -- NOTE: Magic number -1，见 Iterator:next() 的说明
  -- (以上说明主要针对 ScriptTranslation)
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
  -- lazy loading
  if not self.dict:isLoaded() then self.dict:load() end
  simeDebug("walk to:", input)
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

-- TODO: 未处理反查码表，反查码表的权重信息待设计
function DictIter:getWeight(state)
  if not self.dict:isLoaded() then self.dict:load() end
  state = self:getFirstChild(state)
  local id = state and self.dict.key:getBase(state)
  local weight_state = id and self.dict.value:step(id, 9) -- '\t'
  -- TODO: 使用算法或其它方法调整该默认值
  return weight_state and assert(self.dict.value:getBase(weight_state)) or 5000000
end

--- Key Value Set ----------------------------------------------- {{{1

---@class KeyValueSet
---@field keys string[]
---@field values string[]
---@field weights table<string, integer>
---@field map table<string, string[]>
---@field encoder_map table<string, string>
---@field reverse_map table<string, string[]>
---@field reverse_value table<string, string>: 仅用于实现按权重排序时 key -> reverse_key -> value 的查找
---@field opts table<string, any>
---@field origin_set KeyValueSet
---@field has_weights boolean
---@field private K integer: static const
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
  -- TODO: 自定义编码规则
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
  -- 文字、编码、权重、造词码、其他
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
  -- NOTE: 靠前词典优先设置权重信息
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
    -- NOTE: pushLine 中已提前排除 origin_set 中不存在的 text(value)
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

--- Build Tools ------------------------------------------------- {{{1

---@class DictTools
local DictTools = Module()

---@private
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

-- 处理码表中的码，code(pattern) -> new code(repl)
-- fuzz 和 abbrev 不予实现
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

--- Translation ------------------------------------------------- {{{1

---@class Candidate
---@field private text string
---@field comment string
---@field getText fun(self): string

---@param text any?
---@param comment string?
---@return Candidate
local function NewCandidate(text, comment, getTextFunc)
  return {
    text = text or "",
    comment = comment,
    getText = getTextFunc or function(self)
      return self.text
    end,
  }
end

---@class Translation : Object
---@field public refine fun(self: Translation, byte: integer)
---@field public next fun(): boolean
---@field public peek fun(): Candidate
---@field public isConsumed fun(): boolean
---@field public seekCandidate fun(self: Translation, offset: integer)

--- Simple Translation ------------------------------------------ {{{2

---@class SimpleTranslation : Translation
---@field protected candidate DictIter?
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
  simeDebug("load value state:", tostring(state))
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
  local ptr = self.candidate:getPtr()
  local diff = math.abs(ptr - offset)
  if offset < diff then
    self.candidate:reset():skip(offset)
  else
    self.candidate:skip(diff, offset < ptr)
  end
end

--- Complex Translation ----------------------------------------- {{{2

---@class ComplexTranslation : Translation
---@field protected candidates DictIter[]
---@field protected anchor integer
---@field protected ptr integer
--- TODO: 多词典需要考虑权重时，按有序合并数组的方式进行，选头部最大的一项
local ComplexTranslation = Class()

function ComplexTranslation:init(cands)
  self.candidates = cands
  self.anchor = 1
  self.ptr = 0
end

function ComplexTranslation:refine(byte)
  for _, cand in ipairs(self.candidates) do
    cand:reset():move(byte)
  end
  self.anchor = 1
  self.ptr = 0
end

function ComplexTranslation:next()
  self.ptr = self.ptr + 1
  local state
  while state == nil and self.anchor <= #self.candidates do
    state = self.candidates[self.anchor]:next()
    if state == nil then self.anchor = self.anchor + 1 end
  end
  simeDebug("load value state:", tostring(state))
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
  -- TODO: 使用双向迭代优化，ptr 成员已准备好
  -- 可以检查当前迭代器可向后迭代多少，耗尽的迭代器可迭代容量大小，其余可迭
  -- 代当前位置的大小
  local diff = math.abs(self.ptr - offset)
  if offset < diff or true then
    -- local of, ac = offset, self.anchor
    -- for i, cand in ipairs(self.candidates) do
    --  if i > ac then break end
    --  if of <= 0 then
    --    cand:reset()
    --  else
    --    local is_consumed, ptr = cand:isConsumed(), cand:getPtr()
    --    if is_consumed and ptr - 1 <= of then
    --      of = of - ptr + 1
    --    elseif is_consumed then
    --      cand:reset():skip(of)
    --      of = 0
    --      self.anchor = i
    --    else
    --      local diff = math.abs(ptr - of)
    --      if of < diff then
    --        cand:reset():skip(of)
    --        of = 0
    --        self.anchor = i
    --      else
    --        cand:skip(diff, of < ptr)
    --        if of <= ptr then
    --          of = 0
    --          self.anchor = i
    --        else
    --          local skipped = cand:getPtr() - (cand:isConsumed() and 1 or 0)
    --          assert(skipped >= of)
    --          of = of - skipped
    --          if of <= 0 then self.anchor = i end
    --        end
    --      end
    --    end
    --  end
    --  消耗 of，of < ptr 则使用 reset():skip 或 skip(backward)，更新 anchor
    -- end
    --
    -- 或者使用简化逻辑：
    -- local of = offset
    -- for i = 1, math.min(self.anchor, #self.candidates) do
    --  if of <= 0 then
    --    self.candidates[i]:reset()
    --  else
    --    local is_consumed, ptr = self.candidates[i]:isConsumed(), self.candidates[i].getPtr()
    --    if is_consumed and of >= ptr - 1 then
    --      of = of - ptr + 1
    --    else
    --      self.candidates[i]:reset():skip(of)
    --      local skipped = self.candidates[i]:getPtr() - (self.candidates[i]:isConsumed() and 1 or 0)
    --      of = of - skipped
    --    end
    --    if of <= 0 then
    --      self.anchor = i
    --    end
    --  end
    -- end
    for i = 1, math.min(self.anchor, #self.candidates) do
      self.candidates[i]:reset()
    end
    self.anchor = 1
    local idx = 1
    while idx <= offset and self.anchor <= #self.candidates do
      if self.candidates[self.anchor]:next() == nil then
        self.anchor = self.anchor + 1
      else
        idx = idx + 1
      end
    end
  else
    -- 区分向前还是向后迭代
    -- while diff > 0 do
    --  判断可迭代数
    --  完成迭代，就近迭代
    --  更新 diff
    --  未结束则更新 anchor
    -- end
  end
  -- TODO: 更新 self.ptr
end

--- Script Translation ------------------------------------------ {{{2

---@class ScriptTranslation : SimpleTranslation
---@field private separation integer[][][]: [0 for current byte, other for (tail, state) pair]
---@field private to_update integer[]
---@field private abbre boolean
---@field private ptr integer
local ScriptTranslation = Class({}, SimpleTranslation)

function ScriptTranslation:init(cand, input)
  self.candidate = cand
  self.separation = {}
  self.to_update = {}
  self.abbre = false
  self.ptr = 0

  -- TODO: 候选策略：成句输入时首项为句子，后续为最长匹配到最短匹配对应的精准候选
  -- 精准候选可以添加 tab 限定范围
  -- 最长匹配可以先和首项候选一起，先完成最长项分割，然后首项候选暂时选择各
  -- 段首选
  for i = 1, #input do
    self:updateSeparation(input:byte(i))
  end
  local head_separation = self.separation[1]
  local state = head_separation and #head_separation > 0
                and head_separation[#head_separation][2] or Dict.INITIAL_KEY
  self.candidate:reroot(state)
end

---@private
---@param new_byte integer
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
  -- TODO: backspace 优化时，separation 根据 len 删除即可
  -- to_update 可能需要重新构建
end

---音节尾结点保存最优来源与相应权重，然后从终点反向遍历得到整体最优路径
---TODO: 增量处理
---@private
function ScriptTranslation:getOptimalSeparation()
  -- (partial_weight, optimal_head)[] （partial_weight 为到达当前路径的最优权重，与 optimal_head 路径相对应）
  local optimal_tail = {{0}}
  local last_tail

  -- TODO: 当前 separation 暂未对末尾的未完成音节做特殊切分
  for i, separation in ipairs(self.separation) do
    if optimal_tail[i] then
      for _, pair in ipairs(separation) do
        -- NOTE: Magic number TODO: use Constants
        local tail, state = pair[1], pair[2]
        local weight = self.candidate:getWeight(state)
        local partial_weight = weight + optimal_tail[i][1]
        -- 更新相关终点的起始权重与对应的音节段起点
        if not optimal_tail[tail + 1] then
          optimal_tail[tail + 1] = {partial_weight, i}
          last_tail = math.max(last_tail or 0, tail + 1)
        elseif partial_weight <= optimal_tail[tail + 1][1] then
          -- NOTE: 使用小于还是使用小于等于完全取决于这里希望靠前词组更短还是更长
          optimal_tail[tail + 1][1] = partial_weight
          optimal_tail[tail + 1][2] = i
        end
      end
    end
  end

  simeDebug(last_tail)
  local result = { (not last_tail or last_tail <= #self.separation) and #self.separation or nil }
  while last_tail and last_tail > 0 do
    table.insert(result, 1, last_tail - 1)
    last_tail = optimal_tail[last_tail][2]
  end
  -- TODO: 未处理末尾未完成音节情况下的特判
  if result[1] ~= 0 then table.insert(result, 1, 0) end

  return result
end

---@private
function ScriptTranslation:getFirstCandidate()
  local optimal_separation = self:getOptimalSeparation()
  local cur_sep_idx = 2
  simeDebug(vim.inspect(optimal_separation))
  local components = {}
  local node, current_tail
  for i, separation in ipairs(self.separation) do
    -- if not node and #separation == 0 then break end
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
  -- TODO: 改用新的专有迭代器，以获取长度递减的首音节候选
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

--- Macro Translation ------------------------------------------- {{{2

---@class MacroTranslation: Translation
---@field private macros table<string, Candidate[]>
---@field private cur_id integer
local MacroTranslation = Class()

function MacroTranslation:init(macros)
  self.macros, self.cur_id = macros or {}, 0
end

function MacroTranslation:refine(byte)
  _ = byte
  -- [UNIMPLEMENTED]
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

--- Dict Manager ------------------------------------------------ {{{1
--- Dict Manager Factory ---------------------------------------- {{{2

---@class DictManagerFactory Singleton
---@field private dict_pool table<string, Dict>
---@field private dict_ref_counters table<string, integer>
local DictManagerFactory = Class({ dict_pool = {}, dict_ref_counters = {} })

function DictManagerFactory:create(db_mode, dict_path)
  -- TODO: 暂时不能选择不加载反查码表
  if not (db_mode and dict_path) then return end
  local file = assert(io.open(dict_path, "rb") or io.tmpfile(), "Cannot open tmpfile")
  -- 读取文件头，获取哈希
  ---@type DictMetaInfo
  local meta_info = DictMetaInfo(file:read((HEADER_SIZE + 2) * 4))
  file:close()

  -- TODO: 如果词典已加载，且模式相符，则返回该词典，引用计数加一
  -- （如何管理多种模式的同一词典？还是假定同一词典不会以不同模式重复打开？）
  local dict = self.dict_pool[meta_info.hash]
  if dict then
    self.dict_ref_counters[meta_info.hash] = self.dict_ref_counters[meta_info.hash] + 1
    return dict
  end

  -- 查看是否为反查码表，如果是，则加载原码表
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
  -- 调整 Dict 的初始化方式，传入解析到的文件头（已完成）
  -- 未传入则可以认为是新创建的词典
  -- （但新创建的词典通常用于词典的构建，然后这个场景下不用 DictManager）
  -- （或许之后需要用 DictManager（字节码逻辑构筑在 DictManager 之上））
  --
  -- TODO:
  -- 管理新建字典，自建索引作为字典的临时索引
  -- 倾向于运行时不修改字典，这会对哈希管理带来压力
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

--- Dict Manager ------------------------------------------------ {{{2

---@class DictManager
---@field protected dicts Dict[]
---@field private single_dict boolean
local DictManager = Class()

---@param dicts Dict[]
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

--- Script Dict Manager ----------------------------------------- {{{2

---@class ScriptDictManager : DictManager method: close
local ScriptDictManager = Class({}, DictManager)

function ScriptDictManager:getTranslation(input)
  local candidate = DictIter(self.dicts[1])
  return ScriptTranslation(candidate, input)
end

--- Macro Dict -------------------------------------------------- {{{2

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

---@class MacroDict
---@field private anchor integer
---@field private macros table<string, Macro[]>
---@field command table<string, any>
---@field hijack boolean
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

--- Simple FSM Implements --------------------------------------- {{{1
--- Utils ------------------------------------------------------- {{{2

---@class Macro
---@field name string
---@field catagory string
---@field hijack boolean
---@field display fun(Macro, Context, table):Candidate
---@field trigger fun(Macro, Context, table):boolean

---@class SwitchMacro: Macro
---@field switch string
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
  -- TODO: 当前使用方案的 eval 宏支持配置显示与结果计算分离
  -- 如果 expr 为 table 则在 display 与 trigger 阶段调用不同的函数
  ctx.composition.output = tostring(self.expr(args))
  return true
end

--- Base State -------------------------------------------------- {{{2

---@class State
---@field protected db DictManager?
---@field protected preedit_format (fun(string): string)[]?
---@field protected alphabet Matcher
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

---@class EmptyState: State
local EmptyState = Class({}, State)
---@class ChineseState: State
---@field private db DictManager
---@field private max_code_len integer
local ChineseState = Class({ alphabet = Matcher('abcdefghijklmnopqrstuvwxy') }, State)
---@class MacroState: State
---@field private db MacroDict
local MacroState = Class({}, State)
---@class NumberState: State
local NumberState = Class({ alphabet = Matcher('0123456789.:') }, State)
---@class EnglishState: ChineseState
---@field private db DictManager
local EnglishState = Class({ alphabet = Matcher("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/'._-") }, ChineseState)
---@class ReverseLookupState: ChineseState
---@field private db DictManager
local ReverseLookupState = Class({}, ChineseState)

function State:loadCandidate(ctx)
  if self.db then
    ctx.composition:renewCandidate(ctx, ctx.composition.input, self.db)
  end
end

-- For output the original input chars
-- 可见字符（不含空格）除了数字模式可能不处理，其他模式都会处理掉
-- 因此该函数仅用于处理不可见字符，但本意是用于处理输入法不处理的按键的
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
    -- TODO: 可优化，使用迭代器时通过 check 回溯即可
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

--- Empty State ------------------------------------------------- {{{2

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

--- Chinese State ----------------------------------------------- {{{2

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
    -- 含大写字母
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
  -- 无可选项时使键失效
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

--- Macro State ------------------------------------------------- {{{2

function MacroState:init(macros_set)
  -- TODO: 添加 substate 用于处理宏中的中文输入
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
    -- self:enter(ctx, input)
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
      -- TODO: 为 candidate 添加 getComment 方法
      ctx.composition.display[id] = command:display(ctx, self.db.command.args)
    end
  elseif not ctx.switches.ignore_mismatch then
    ctx:appendOutput(ctx.composition.input)
    return self:clear(ctx, input)
  end
  return MacroState
end

--- Number State ------------------------------------------------ {{{2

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

--- English State ----------------------------------------------- {{{2

-- 复用 init letter select redirect page getProcessor
function EnglishState:refineCandidate(ctx, input)
  ctx.composition:refineCandidate(ctx, input:lower():byte(1))
end

function EnglishState:loadCandidate(ctx)
  ctx.composition:renewCandidate(ctx, ctx.composition.input:lower(), self.db)
end

--- Reverse Lookup State ---------------------------------------- {{{2

function ReverseLookupState:loadCandidate(ctx)
  ctx.composition:renewCandidate(ctx, ctx.composition.input:sub(2), self.db)
end

--- Composition & Context ---------------------------------------------- {{{1

---@class Composition
---@field input string
---@field selected_candidate integer
---@field display Candidate[]: items to be displayed, include items to be selected and input chars.
---@field output string?: nil for origin input and '' for empty output, when confirm is true the output is written on the screen
---@field confirm boolean: whether the output should be written.
---@field page_offset integer: work with display and candidate, which range of candidate items will be displayed
---@field preedit_format (fun(code):string)[]
---@field private translation Translation?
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
  -- TODO: 去重逻辑待实现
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

---@param idx integer
---@return Candidate?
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

---@param dict DictManager
---@param ctx Context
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

---@param ctx Context
---@param is_up boolean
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

---@class Context
---@field punct table<string, string|string[]>
---@field punc_state table<string, integer>
---@field page_size integer
---@field switches table<string, boolean|string>
---@field composition Composition
---@field toggle_event fun()[]
---
---@field current_schema string: TODO: 添加 Schema 类或 Dict 类加强，并可以
---                                    通过方法获取到相关信息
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
-- TODO: help to simplify `clear` function of State
-- function Context:commitText(output)
--   self.composition.output = self.composition.output .. output
--   self.composition.confirm = true
--   self.composition:reset()
-- end

function Context:close()
  ReverseLookupState.db:close()
  EnglishState.db:close()
  ChineseState.db:close()
end

--- Interface --------------------------------------------------- {{{1

---@class Engine
---@field private context Context
---@field private state State
local Engine = Class()

---@param user_config table?
function Engine:init(user_config)
  self.state = EmptyState
  self.context = Context(user_config)
end

function Engine:close()
  simeDebug("Closing engine...")
  self.context:close()
  simeDebug("Close engine.")
end

---@param input string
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

--- }}}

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

return {
  KeyCode = KeyCode,
  DictTools = DictTools,
  Engine = Engine,
  Macro = { SwitchMacro = SwitchMacro, EvalMacro = EvalMacro }
}
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
