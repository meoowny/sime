local farray = require"trie".Farray

local farr = farray.open"tests/ab.bin"
if farr == nil then return end

print("num: " .. farr[3030])

farr:close()
