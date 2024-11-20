local farray = require "farray".farray

local farr = farray.dump("tests/test.bin", { 2, -5, 8, [9] = 9 })

if farr == nil then return end

print("num: " .. farr[2])
print("2: " .. farr[3])
print("2: ", farr[9])
---[[
local loadedArray = farr:to_array()
for i = 1, 2147483648 / 128 do
  loadedArray[i] = i
end
farray.dump("tests/ab.bin", loadedArray)
--]]

farr:close()
