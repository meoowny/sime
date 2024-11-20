local E7 = 2 ^ 7
local E8 = 2 ^ 8
local E32 = E8 ^ 4

local function parseInt(str)
  if not str or #str < 4 then return end
  local b1, b2, b3, b4 = str:byte(1, 4)
  if b1 >= E7 then
    b1 = b1 - E8
  end

  return ((b1 * E8 + b2) * E8 + b3) * E8 + b4
end

local function dumpInt(num)
  local n = num % E32
  local b4 = n % E8
  n = math.floor(n / E8)
  local b3 = n % E8
  n = math.floor(n / E8)
  local b2 = n % E8
  n = math.floor(n / E8)
  local b1 = n % E8

  return string.char(b4, b3, b2, b1)
end

return {
  parse = parseInt,
  dump = dumpInt,
}
