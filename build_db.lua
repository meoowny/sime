local Trie = require"trie"

local trie = Trie.new(nil, "w")

--[[
print(trie:contain("测试"))
local state = trie:push("测试")
print(trie:contain "测")
print(trie:contain "测试")
print(trie:contain "测试对于")
trie:mark_leaf(trie:insert(state, "对于"))
print(trie:contain "测试对")
print(trie:contain "对于这个")
--]]

for line in io.lines('./yuhao.txt') do
  local pair = vim.split(line, ' ')
  trie:push(pair[1], pair[2])
end

trie:dump"db"
-- vim: set tw=75 ts=2 sw=2 nu nuw=4 list lcs=eol\:$:
