local simeDebug = require("nime.utils.misc").simeDebug

---@class DatrieIterator
---@field private trie Datrie
---@field private root_state integer?
---@field private current_state integer?
---@field private bytes integer[]
local Iterator = {}

function Iterator.new(trie, root_state)
  return setmetatable({ trie = trie, root_state = root_state, current_state = root_state, bytes = {} }, { __index = Iterator })
end

function Iterator:reroot(root_state)
  self.root_state = root_state
  self.current_state = root_state
  self.bytes = {}
end

function Iterator:move(byte)
  simeDebug("move to:", string.char(byte), byte, string.char(unpack(self.bytes)))
  if self.current_state == nil then return self end
  self.current_state = self.trie:step(self.current_state, byte)
  self.root_state = self.current_state
  self.bytes = {}
  return self
end

function Iterator:next()
  while true do
    if self.current_state == nil then return end
    local next_state, new_byte = self.trie:getNextChild(self.current_state, true)

    if next_state and new_byte then
      table.insert(self.bytes, new_byte)
      self.current_state = next_state
    else
      while self.bytes[1] do
        local current_byte = table.remove(self.bytes)
        local parent_state = self.trie:getCheck(self.current_state)
        assert(parent_state, "Invalid state")
        local sibling_state, sibling_byte = self.trie:getNextChild(parent_state, true, current_byte + 1)
        if sibling_state then
          table.insert(self.bytes, sibling_byte)
          self.current_state = sibling_state
          break
        else
          self.current_state = parent_state ~= self.root_state and parent_state or nil
        end
      end
    end

    if self.current_state == nil or self.trie:isLeaf(self.current_state) then
      simeDebug("next state:", self.current_state)
      return self.current_state
    end
  end
end

function Iterator:skip(n)
  for _ = 1, n do
    if self:next() == nil then break end
  end
  return self
end

function Iterator:isConsumed()
  return self.current_state == nil
end

function Iterator:reset()
  self.current_state = self.root_state
  self.bytes = {}
  return self
end

function Iterator:clear()
  self.root_state = nil
  return self:reset()
end

return Iterator
