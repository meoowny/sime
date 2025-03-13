local Bytes = require("nime.utils.bytes")

---@class Marray
---@field private trie integer[]
---@field private anchor integer?
---@field private buf_len integer?
---@field private buf string?
---@field get fun(Marray, integer): integer
---@field set fun(Marray, integer, integer)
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

return Marray
