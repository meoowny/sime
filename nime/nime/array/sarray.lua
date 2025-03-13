local Bytes = require("nime.utils.bytes")

---@class Sarray
---@field private buf string
---@field private anchor integer
---@field private length integer?
---@field get fun(Sarray, integer): integer
---@field set fun(Sarray, integer, integer)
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

return Sarray
