---@class Datrie
local datrie = require"trie".Datrie

function datrie:has_prefix(prefix)
  local state = self:walk(prefix)
  return state ~= nil
end

function datrie:contain(value)
  local state = self:walk(value)
  return state ~= nil and self:isLeaf(state)
end

local trie = datrie.new"db"
--for _ = 1, 1000 do
  print(trie:has_prefix "测", trie:contain "测")
  print(trie:has_prefix "测试", trie:contain "测试")
  print(trie:has_prefix "测试对于", trie:contain "测试对于")
  print(trie:has_prefix "测试对", trie:contain "测试对")
  print(trie:has_prefix "对于这个", trie:contain "对于这个")
  print(trie:has_prefix "aabc", trie:contain "aabc")
  print(trie:has_prefix "aabb", trie:contain "aabb")
--end

local iter = trie:rangeQuery("pp")
---[[
for state in iter.next, iter do
  print(state .. ": " .. string.char(unpack(trie:getValue(state))))
end
--]]
iter:reset():move(string.byte('p')):reset():step(string.byte('p'))
print("Reset")
for state in iter.next, iter do
  print(state .. ": " .. string.char(unpack(trie:getValue(state))))
end

trie:close()
