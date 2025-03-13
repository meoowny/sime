local Bytes = require("nime.utils.bytes")
local misc = require("nime.utils.misc")
local NoopOperator = misc.NoopOperator
local simeDebug = misc.simeDebug

---@class Farray
---@field private file file*
---@field private anchor integer
---@field private length integer?
---@field private cache LRUCache
---@field get fun(Farray, integer): integer
---@field set fun(Farray, integer, integer)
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
  simeDebug("try get:", self.anchor + key, self.cache.page_fault_counter, self.cache.ins_counter, self.cache.page_fault_counter / self.cache.ins_counter, self.cache.size)
  return Bytes.parseInt(self.cache:check(self.anchor + key)) or 0
end

function Farray:len()
  return self.length or self.file:seek('end') / 4
end

function Farray:dump(file)
  self.file:seek("set", (self.anchor + 1) * 4)
  file:write(self.file:read(self.length and (self.length * 4) or "*a"))
end

return Farray
