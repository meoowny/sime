local bit = require "bit" -- used for signed 32 bit numbers

---@class Farray
---@field private file file*
local Farray = { type = "Farray" }

---
--- Bytecode Handler
---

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

function Farray.open(filename, _)
  local file = io.open(filename, "rb")
  local is_empty = file == nil or file:read(8) == nil
  local arr = { file = not is_empty and file or io.tmpfile(), is_empty = is_empty }
  return setmetatable(arr, {
    __index = function(self, key)
      if type(key) == "number" then
        self.file:seek("set", key * 4)
        -- when beyond eof, set to default as 0
        local result = Farray.parseInt(self.file:read(4)) or 0
        return result
      elseif type(key) == "string" then
        return Farray[key]
      end
    end,
    __newindex = function() end,
  })
end

function Farray:close()
  self.file:close()
end

---get the max index of an array
---@param arr integer[]
---@return integer
local function max_key(arr)
  local max = #arr
  for i in pairs(arr) do
    max = i > max and i or max
  end
  return max
end

---@param filename string
---@param arr integer[]
---@return Farray?
function Farray.dump(filename, arr)
  local file = io.open(filename, "wb")
  if file == nil then return end

  file:seek("set", 4)
  for i = 1, max_key(arr) do
    file:write(Farray.dumpInt(arr[i] or 0))
  end
  file:close()

  return Farray.open(filename)
end

---@return integer[]
function Farray:to_array()
  local result = {}
  self.file:seek("set", 4)
  while true do
    local byte = self.file:read(4)
    if byte == nil then break end
    table.insert(result, Farray.parseInt(byte))
  end
  return result
end

---
--- Marray
---

---@class Marray
---@field private trie integer[]
local Marray = { type = "Marray", close = function() end }

---@param filename string
---@param default integer[]
---@return Marray
function Marray.open(filename, default)
  local trie = Farray.open(filename)
  local arr = { trie = trie.is_empty and default or trie:to_array() }
  return setmetatable(arr, {
    __index = function(self, key)
      return self.trie[key] or Marray[key]
    end,
    __newindex = arr.trie,
  })
end

function Marray:to_array()
  return self.trie
end

---
--- Warray
---

---@class Warray
---@field private buf string
local Warray = { type = "Warray", close = function() end }

function Warray.open(filename, _)
  local file = io.open(filename, "rb")
  local buf = file and file:seek("set", 4) and file:read("*a") or ""
  local _ = file and file:close()
  local arr = { buf = buf }
  return setmetatable(arr, {
    __index = function(self, key)
      local tail = 4 * key
      return Farray.parseInt(self.buf:sub(tail - 3, tail))
    end,
    __newindex = function() end,
  })
end

function Warray:to_array()
  local result = {}
  for byte in self.buf:gmatch("....") do
    table.insert(result, Farray.parseInt(byte))
  end
  return result
end

return {
  farray = Farray,
  marray = Marray,
  warray = Warray,
}
-- vim: set tw=75 ts=2 sw=2 nu nuw=4 list lcs=eol\:$:
