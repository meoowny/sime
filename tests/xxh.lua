local bnot, band, bor, bxor = bit.bnot, bit.band, bit.bor, bit.bxor

-- 原生 bit 库会先将 n 取余
local function llshift(x, n)
  return n >= 32 and 0 or bit.lshift(x, n)
end
local function lrshift(x, n)
  return n >= 32 and 0 or bit.rshift(x, n)
end

local mt = {}
---@class Num64
---@field private hi integer
---@field private lo integer
local Num64 = setmetatable({}, mt)
Num64.__index = Num64

---@param hi integer
---@param lo integer
---@return Num64
function mt:__call(hi, lo)
  return setmetatable({ hi = hi, lo = lo }, Num64)
end

function Num64:clone()
  return setmetatable({ hi = self.hi, lo = self.lo }, Num64)
end

function Num64:__tostring()
  return ("%08X"):format(self.hi):sub(-8, -1) .. ("%08X"):format(self.lo):sub(-8, -1)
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
  if n < 32 then return band(self.lo, llshift(1, n)) ~= 0
  else return band(self.hi, llshift(1, n - 32)) ~= 0 -- n >= 64 时 lshift 结果为零
  end
end

---@param other Num64
---@return Num64
function Num64:add(other)
  self:standarlize()
  other:standarlize()
  local lo = self.positive(self.lo) + self.positive(other.lo)
  local hi = self.hi + other.hi + self.carry(lo)
  self.hi, self.lo = hi, lo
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
      self:add(multiplicand:lshift(offset))
    end
  end
  return self
end

---@param other Num64
---@return Num64
function Num64:xor(other)
  self.hi, self.lo = bxor(self.hi, other.hi), bxor(self.lo, other.lo)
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

---@param hi integer
---@param lo integer
---@return Num64
function Num64:bareBorInSitu(hi, lo)
  self.hi = bor(self.hi, hi)
  self.lo = bor(self.lo, lo)
  return self
end

---@param n integer
---@return Num64
function Num64:lshift(n)
  self:standarlize()
  if n < 32 then
    return Num64(bor(llshift(self.hi, n), lrshift(self.lo, 32 - n)), llshift(self.lo, n))
  else
    return Num64(llshift(self.lo, n - 32), 0)
  end
end

---@param n integer
---@return Num64
function Num64:rshift(n)
  self:standarlize()
  if n < 32 then
    return Num64(lrshift(self.hi, n), bor(lrshift(self.lo, n), llshift(self.hi, 32 - n)))
  else
    return Num64(0, lrshift(self.hi, n - 32))
  end
end

---@param n integer
---@return Num64
function Num64:rotl(n)
  local a = self:lshift(n)
  local b = self:rshift(64 - n)
  self.hi, self.lo = bor(a.hi, b.hi), bor(a.lo, b.lo)
  return self
end

---@param data integer[16]
---@param pos integer
---@return Num64
function Num64.readU32LE(data, pos)
  return Num64(0, data[pos + 0])
      :bareBorInSitu(0, llshift(data[pos + 1], 8))
      :bareBorInSitu(0, llshift(data[pos + 2], 16))
      :bareBorInSitu(0, llshift(data[pos + 3], 24))
end

---@param data integer[32]
---@param pos integer
---@return Num64
function Num64.readU64LE(data, pos)
  return Num64.readU32LE(data, pos)
      :bareBorInSitu(llshift(data[pos + 4], 0), 0)
      :bareBorInSitu(llshift(data[pos + 5], 8), 0)
      :bareBorInSitu(llshift(data[pos + 6], 16), 0)
      :bareBorInSitu(llshift(data[pos + 7], 24), 0)
end

---@class XXH64
---@field private seed Num64
---@field private acc Num64[4]
---@field private total_len Num64
---@field private buf_ptr integer
---@field private buf integer[32]
local XXH64 = {}
XXH64.__index = XXH64

local PRIME64_1 = Num64(0x9E3779B1, 0x85EBCA87)
local PRIME64_2 = Num64(0xC2B2AE3D, 0x27D4EB4F)
local PRIME64_3 = Num64(0x165667B1, 0x9E3779F9)
local PRIME64_4 = Num64(0x85EBCA77, 0xC2B2AE63)
local PRIME64_5 = Num64(0x27D4EB2F, 0x165667C5)

---@param seed Num64?
---@return XXH64
function XXH64.new(seed)
  seed = seed or Num64(0, 0)
  return setmetatable({
    seed = seed,
    acc = {
      seed:clone():add(PRIME64_1):add(PRIME64_2),
      seed:clone():add(PRIME64_2),
      seed:clone(),
      seed:clone():add(PRIME64_1:neg()),
    },
    total_len = Num64(0, 0),
    buf_ptr = 1,
    buf = {},
  }, XXH64)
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

  return acc:xor(acc:rshift(33))
      :mul(PRIME64_2):xor(acc:rshift(29))
      :mul(PRIME64_3):xor(acc:rshift(32)) -- 强依赖于求值顺序
end

print("Hasher: ")
do
  local hasher = XXH64.new()
  print(hasher:finish())
end
do
  local hasher = XXH64.new()
  hasher:update({ ("hello"):byte(1, -1) })
  print(hasher:finish())
end
do
  local hasher = XXH64.new()
  hasher:update({ ("hello world"):byte(1, -1) })
  print(hasher:finish())
end
do
  local hasher = XXH64.new()
  hasher:update({ ("hello world with a wonderful wish for the beauty any where, no one doesn't like the wonderful world")
      :byte(1, -1) })
  print(hasher:finish())
end
do
  local hasher = XXH64.new()
  local file = io.open("zh.bin", "rb")
  if not file then
    print("Cannot open file")
    return
  end
  local i = 0
  while true do
    i = i + 1
    local content = file:read(2048)
    if not content then break end
    hasher:update({ content:byte(1, -1) })
    if i % 1000 == 0 then
      print(i, "Over")
    end
  end
  file:close()
  print(hasher:finish())
end
