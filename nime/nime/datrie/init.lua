local Farray = require("nime.array.farray")
local Marray = require("nime.array.marray")
local Sarray = require("nime.array.sarray")
local simeDebug = require("nime.utils.misc").simeDebug

---@class Datrie
---@field private base Farray|Marray|Sarray
---@field private check Farray|Marray|Sarray
local Datrie = { INITIAL_STATE = 1, ROOT_CHECK = -2 }

---@param file file*
---@param mode? "f"|"r"|"w": default as 'f'
---@param anchor integer
---@param length integer
---@param buffer_or_cache string|LRUCache
---@return Datrie
function Datrie.open(file, mode, anchor, length, buffer_or_cache)
  local Array = mode == "r" and Sarray or mode == "w" and Marray or Farray
  local base = Array.open(file, { 1 }, anchor, length, buffer_or_cache)
  local check = Array.open(file, { Datrie.ROOT_CHECK }, anchor + length + 1, length, buffer_or_cache)
  return setmetatable({ base = base, check = check }, { __index = Datrie })
end

function Datrie:close()
  self.base:close()
  self.check:close()
end

local counter = 0
function Datrie:dump(file)
  local len, spare = self.base:len(), 0
  for state = 1, len do
    if self:isSpare(state) then spare = spare + 1 end
  end
  print(("(%s): %d/%d -> %f%%"):format(self.base.type, spare, len, spare / len * 100))
  print(counter)

  self.base:dump(file)
  self.check:dump(file)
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

  if self.check:get(next_state) == state then
    return next_state
  elseif not self:isSpare(next_state) then
    local conflict_state = self.check:get(next_state)
    local child_bytes, conflict_child_bytes = self:getChildBytes(state), self:getChildBytes(conflict_state)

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
  counter = counter + 1
  local old_base = self.base:get(old_state)
  self.base:set(new_state, old_base)
  self.check:set(new_state, parent_state)

  old_base = math.abs(old_base)
  for _, byte in ipairs(self:getChildBytes(old_state)) do
    self.check:set(old_base + byte, new_state)
  end
  self.base:set(old_state, nil)
  self.check:set(old_state, nil)
end

--- Query ------------------------------------------------------- {{{2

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

--- Getter ------------------------------------------------------ {{{2

function Datrie:getChildBytes(state)
  local result = {}
  local base = self:getBase(state)
  if base == nil then return result end
  for child_state = base + 255, base, -1 do
    if self.check:get(child_state) == state then
      local byte = child_state - base
      table.insert(result, byte)
    end
  end
  return result
end

function Datrie:getNextChild(state, ignore_leaf, anchor_byte)
  local is_leaf, base = self:isLeaf(state)
  if ignore_leaf and is_leaf then return nil end
  base = math.abs(base or 0)
  for byte = anchor_byte or 0, 255 do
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

return Datrie
