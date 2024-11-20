local datrie = require"trie"

local trie = datrie.new"db"
--for _ = 1, 1000 do
  print(trie:has_prefix"测", trie:contain "测")
  print(trie:has_prefix"测试", trie:contain "测试")
  print(trie:has_prefix"测试对于", trie:contain "测试对于")
  print(trie:has_prefix"测试对", trie:contain "测试对")
  print(trie:has_prefix"对于这个", trie:contain "对于这个")
  print(trie:has_prefix"aabc", trie:contain "aabc")
  print(trie:has_prefix"aabb", trie:contain "aabb")
--end

local iter = trie:range_query("pp")
---[[
iter:each(function (state)
  print(state .. ": " .. string.char(unpack(trie:get_value(state))))
end)
--]]
iter:reset():step(string.byte('p')):reset():step(string.byte('p'))
print("Reset")
iter:each(function (state)
  print(state .. ": " .. string.char(unpack(trie:get_value(state))))
end)

trie:close()
