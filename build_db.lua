local Trie = require"trie"

local trie = Trie.new(nil, "w")

for line in io.lines('./yuhao.txt') do
  local pair = vim.split(line, ' ')
  trie:push(pair[1], pair[2])
end

trie:dump"db"
-- vim: set tw=75 ts=2 sw=2 nu nuw=4 list lcs=eol\:$:
