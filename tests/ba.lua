local farray = require"farray".farray

local farr = farray.open"tests/ab.bin"
if farr == nil then return end

print("num: " .. farr[3030])

farr:close()
