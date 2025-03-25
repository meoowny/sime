local band, bor, bxor, lshift, rshift = bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift

local Num64 = {}
Num64.__index = Num64

function Num64.new(hi, lo)
    return setmetatable({hi = hi, lo = lo}, Num64)
end
function Num64:__add(other)
    -- __sub __mul __div __mod __pow(^) __unm(negtive) __concat(..) __len(#) __eq __lt __le
    return Num64.new(self.hi + other.hi, self.lo + other.lo)
end
-- >> -sub +add *mul rotl xor(pow) | <<
local a = Num64.new(7, 8)
local b = Num64.new(9, 2)
print(vim.inspect(a + b))
local function add32(a, b)
  return band(a + b, 0xffffffff)
end

local function sub32(a, b)
  return band(a - b, 0xffffffff)
end

local function mul32(a, b)
  a = a % 0x100000000
  b = b % 0x100000000
  local res, base = 0, 1
  while b > 0 do
    if b % 2 == 1 then
      res = (res + base * a % 0x100000000) % 0x100000000
    end
    base = base * 2
    b = rshift(b, 1)
  end
  return res
end

local function rotl(x, n)
  x = band(x, 0xffffffff)
  return bor(lshift(x, n), rshift(x, 32 - n))
end

local function readU32LE(str, pos)
  return bor(
    lshift(str:byte(pos + 0), 0),
    lshift(str:byte(pos + 1), 8),
    lshift(str:byte(pos + 2), 16),
    lshift(str:byte(pos + 3), 24)
  )
end
