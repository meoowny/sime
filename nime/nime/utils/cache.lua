local bit = require "bit" -- used for signed 32 bit numbers

---@class LRUNode
---@field key any
---@field value any
---@field prev LRUNode?
---@field next LRUNode?
local LRUNode = {}
LRUNode.__index = LRUNode

function LRUNode.new(key, value)
  return setmetatable({ key = key, value = value }, LRUNode)
end

---@class LRUCache
---@field private file file*
---@field private capacity integer
---@field private size integer
---@field private hashmap table<integer, LRUNode>
---@field private head LRUNode
---@field private tail LRUNode
---@field public ins_counter integer
---@field public page_fault_counter integer
local LRUCache = { page_size = 4096 }
LRUCache.__index = LRUCache

function LRUCache.new(file, capacity)
  assert(capacity > 0, "Capacity must be positive")
  local self = setmetatable({
    file = file,
    capacity = capacity,
    size = 0,
    hashmap = {},
    head = LRUNode.new(nil, nil),
    tail = LRUNode.new(nil, nil),
    ins_counter = 0, page_fault_counter = 0,
  }, LRUCache)

  self.head.next = self.tail
  self.tail.prev = self.head
  return self
end

function LRUCache:_insert_to_head(node)
  node.prev = self.head
  node.next = self.head.next
  self.head.next.prev = node
  self.head.next = node
end

function LRUCache:_move_to_head(node)
  if node.prev == self.head then return end
  self:_remove_node(node)
  self:_insert_to_head(node)
end

function LRUCache:_remove_node(node)
  node.prev.next = node.next
  node.next.prev = node.prev
  node.prev = nil
  node.next = nil
  return node
end

function LRUCache:check(pos)
  local page_id = bit.rshift(pos, 10)
  local anc = pos * 4 % self.page_size + 1
  local node = self.hashmap[page_id]
  self.ins_counter = self.ins_counter + 1
  if node then self:_move_to_head(node)
  else
    self.page_fault_counter = self.page_fault_counter + 1
    self.file:seek("set", page_id * self.page_size)
    local block = self.file:read(self.page_size)
    node = LRUNode.new(page_id, block)
    self.hashmap[page_id] = node
    self:_insert_to_head(node)
    if self.size >= self.capacity then
      local removed = self:_remove_node(self.tail.prev)
      self.hashmap[removed.key] = nil
    else self.size = self.size + 1
    end
  end
  return node.value:sub(anc, anc + 3)
end

return LRUCache
