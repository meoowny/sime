local array = require "farray"
local abs = math.abs

---@class Datrie
---@field private base Farray|Marray
---@field private check Farray|Marray
local Datrie = { INITIAL_STATE = 1, ROOT_CHECK = -2 }

---@class Iterator
---@field private trie Datrie
---@field private stack integer[]
---@field private root_state integer
local Iterator = {}

---comment
---@param db_path string?
---@param mode? "r"|"w"
---@return Datrie
function Datrie.new(db_path, mode)
  local Array = array.farray
  if mode == "w" then
    Array = array.marray
  end
  local base = Array.open(vim.fs.joinpath((db_path or ""), "trie.base"), { 1 })
  local check = Array.open(vim.fs.joinpath((db_path or ""), "trie.check"), { Datrie.ROOT_CHECK })
  return setmetatable({ base = base, check = check }, { __index = Datrie })
end

function Datrie:close()
  self.base:close()
  self.check:close()
end

function Datrie:dump(path)
  -- BUG: unused __len
  print(#self.base, self.base.type)
  local farray = array.farray
  farray.dump(vim.fs.joinpath((path or ""), "trie.base"), self.base:to_array()):close()
  farray.dump(vim.fs.joinpath((path or ""), "trie.check"), self.check:to_array()):close()
end

function Datrie:is_spare(state)
  return (self.base[state] == nil or self.base[state] == 0)
      and (self.check[state] == nil or self.check[state] == 0)
end

function Datrie:is_leaf(state)
  return self.base[state] and self.base[state] < 0
end

function Datrie:is_root(state)
  return self.check[state] == Datrie.ROOT_CHECK
end

function Datrie:mark_leaf(state)
  if self.base[state] and self.base[state] > 0 then
    self.base[state] = -self.base[state]
  end
end

---comment
---@param state integer
---@param byte integer
---@return integer?
function Datrie:step(state, byte)
  -- base[state] maybe nil, which causes abs panic
  local next_state = abs(self.base[state]) + byte
  if self:is_spare(next_state) then
    return nil
  elseif self.check[next_state] ~= state then
    return nil
  else
    return next_state
  end
end

---
--- Build
---

function Datrie:insert(init_state, value)
  local state = init_state
  for _, byte in ipairs { value:byte(1, -1) } do
    state = self:insert_byte(state, byte)
  end
  return state
end

function Datrie:insert_byte(state, byte)
  local next_state = abs(self.base[state]) + byte

  if self:is_spare(next_state) then
    self.check[next_state] = state
    self.base[next_state] = abs(self.base[state])
  elseif self.check[next_state] ~= state then
    local new_base = self:find_available_base(state, byte)

    self:rebase(state, new_base)
    next_state = new_base + byte

    self.check[next_state] = state
    self.base[next_state] = new_base
  end

  return next_state
end

function Datrie:find_available_base(state, byte)
  local new_base = abs(self.base[state])
  while not self:is_usable(state, new_base, byte) do
    new_base = new_base + 1
  end
  return new_base
end

function Datrie:is_usable(state, new_base, byte)
  local origin_base = abs(self.base[state])
  for child_state = origin_base, origin_base + 256 do
    if self.check[child_state] ~= state then
      goto continue
    end
    local b = (child_state - origin_base)
    local new_state = new_base + b
    if not self:is_spare(new_state) then
      return false
    end
    ::continue::
  end
  local new_state = new_base + byte
  return self:is_spare(new_state)
end

function Datrie:rebase(state, new_base)
  local old_base = abs(self.base[state])
  for byte = 256, 0, -1 do
    local old_state = old_base + byte
    if self.check[old_state] ~= state then
      goto continue
    end
    local new_state = new_base + byte
    self:migrate(old_state, new_state, state)
    ::continue::
  end
  local is_leaf = self:is_leaf(state)
  self.base[state] = new_base
  if is_leaf then
    self:mark_leaf(state)
  end
end

function Datrie:migrate(old_state, new_state, parent_state)
  local old_base = self.base[old_state]
  self.base[new_state] = old_base
  self.check[new_state] = parent_state

  old_base = abs(old_base)
  for state = old_base, old_base + 256 do
    if self.check[state] == old_state then
      self.check[state] = new_state
    end
  end
  self.base[old_state] = nil
  self.check[old_state] = nil
end

function Datrie:push(key, value)
  local state = self:insert(self.INITIAL_STATE, key)
  state = self:insert(state, ' ')
  state = self:insert_byte(state, self:count(state))
  state = self:insert(state, ' ')
  state = self:insert(state, value)
  self:mark_leaf(state)
  return state
end

---
--- Query
---

function Datrie:walk(prefix)
  local state = self.INITIAL_STATE
  for _, byte in ipairs { prefix:byte(1, -1) } do
    local next_state = self:step(state, byte)
    if next_state == nil then return end
    state = next_state
  end
  return state
end

function Datrie:has_prefix(prefix)
  local state = self:walk(prefix)
  return state ~= nil
end

function Datrie:contain(value)
  local state = self:walk(value)
  return state ~= nil and self:is_leaf(state)
end

function Datrie:range_query(prefix)
  local state = self:walk(prefix)
  return Iterator.new(self, state)
end

function Datrie:end_iter()
  return Iterator.new(self)
end

---
--- Getter
---

function Datrie:count(state)
  local count = 0
  local base = self.base[state]
  if base == nil then return 0 end
  base = abs(base)
  for i = base, base + 256 do
    if self.check[i] == state then
      count = count + 1
    end
  end
  return count
end

function Datrie:get_byte(state)
  local parent = self.check[state]
  if parent == nil or parent == 0 then return end
  local base = abs(self.base[parent])
  return state - base
end

function Datrie:get_value(state, delimiter)
  local d = delimiter and string.byte(delimiter)
  local result = {}
  -- local result = ""
  while not self:is_root(state) do
    local byte = self:get_byte(state)
    if byte == nil or d and byte == d then break end
    -- result = string.char(byte) .. result
    table.insert(result, 1, byte)
    state = self.check[state]
  end
  return result
end

---
--- Iterator
---

function Iterator.new(trie, root_state)
  return setmetatable({ trie = trie, stack = { root_state }, root_state = root_state }, { __index = Iterator })
end

function Iterator:step(byte)
  local state = table.remove(self.stack)
  if state == nil then return self end
  local next_state = self.trie:step(state, byte)
  table.insert(self.stack, next_state)
  return self
end

function Iterator:move(byte)
  self:step(byte)
  self.root_state = self.stack[#self.stack]
  return self
end

function Iterator:next()
  while true do
    local state = table.remove(self.stack)
    if state == nil then return end
    for byte = 256, 0, -1 do
      local next_state = self.trie:step(state, byte)
      if next_state == nil then
        goto continue
      end
      table.insert(self.stack, next_state)
      ::continue::
    end

    local current_state = self:peek()
    if current_state == nil or self.trie:is_leaf(current_state) then
      return current_state
    end
  end
end

function Iterator:skip(n)
  for _ = 1, n do
    self:next()
  end
  return self
end

---comment
---@param func fun(state: integer)
function Iterator:each(func)
  for state in self.next, self do
    func(state)
  end
end

function Iterator:peek()
  return self.stack[#self.stack]
end

function Iterator:nth(n)
  return self:skip(n):peek()
end

function Iterator:is_consumed()
  return #self.stack == 0
end

function Iterator:reset()
  self.stack = { self.root_state }
  return self
end

return Datrie
