---@class Farray
---@field private file file*
local Farray = { type = "Farray" }

---
--- Bytecode Handler
---

local E7 = 2 ^ 7
local E8 = 2 ^ 8
local E32 = E8 ^ 4

function Farray.parseInt(value)
  if not value or #value < 4 then return end
  local b1, b2, b3, b4 = value:byte(1, 4)
  if b1 >= E7 then
    b1 = b1 - E8
  end

  return ((b1 * E8 + b2) * E8 + b3) * E8 + b4
end

function Farray.dumpInt(num)
  local n = (num + E32) % E32

  local b4 = n % E8
  n = math.floor(n / E8)
  local b3 = n % E8
  n = math.floor(n / E8)
  local b2 = n % E8
  n = math.floor(n / E8)
  local b1 = n % E8

  return string.char(b1, b2, b3, b4)
end

---
---
---

---get the max index of an array
---@param arr integer[]
---@return integer
local function max_key(arr)
  local max = #arr
  for i in pairs(arr) do
    if i > max then
      max = i
    end
  end
  return max
end

function Farray.dump(filename, arr)
  local file = io.open(filename, "wb")
  if file == nil then return end

  file:seek("set", 4)

  for i = 1, max_key(arr) do
    file:write(Farray.dumpInt(arr[i] or arr[tostring(i)] or 0))
  end
  file:close()

  return Farray.open(filename)
end

---comment
---@return integer[]
function Farray:to_array()
  local result = {}
  local i = 0
  self.file:seek("set")
  while true do
    local byte = self.file:read(4)
    if byte == nil then break end
    result[i] = Farray.parseInt(byte)
    i = i + 1
  end
  return result
end

function Farray.open(filename, default)
  local file = io.open(filename, "rb")
  local arr = { file = file }
  if file == nil or file:read(8) == nil then
    arr.is_empty = true
    arr.file = setmetatable(default or {}, {
      __index = {
        close = function() end,
        read = function() end,
        seek = function() end,
      },
    })
  end
  return setmetatable(arr, {
    __index = function(self, key)
      if type(key) == "number" then
        -- TODO: exception
        self.file:seek("set", key * 4)
        -- when beyond eof, set to default as 0
        local result = Farray.parseInt(self.file:read(4)) or 0
        return result
      elseif type(key) == "string" then
        return Farray[key]
      end
    end,
    __newindex = function(_, _, _)
    end,
  })
end

function Farray:close()
  self.file:close()
end

---
--- Marray
---

---@class Marray
---@field private trie integer[]
local Marray = { type = "Marray" }

---comment
---@param filename string
---@param default integer[]
---@return Marray
function Marray.open(filename, default)
  local trie = Farray.open(filename, default)
  local arr = { trie = default }
  if not trie.is_empty then
    arr.trie = trie:to_array()
  end
  return setmetatable(arr, {
    __index = function(self, key)
      -- NOTE: number to trie and string to Marray
      return self.trie[key] or Marray[key]
    end,
    __newindex = arr.trie,
    __len = function(self)
      print(self.trie[1], "---")
      return #self.trie
    end,
  })
end

function Marray:to_array()
  return self.trie
end

function Marray:close()
end

return {
  farray = Farray,
  marray = Marray,
}
