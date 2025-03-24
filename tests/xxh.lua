local Num64 = {}
Num64.__index = Num64

function Num64.new(hi, lo)
    return setmetatable({hi = hi, lo = lo}, Num64)
end
function Num64:add(other)
    return Num64.new(self.hi + other.hi, self.lo + other.lo)
end
function Num64:__add(other)
    -- __sub __mul __div __mod __pow(^) __unm(negtive) __concat(..) __len(#) __eq __lt __le
    return self:add(other)
end
-- >> -sub +add *mul rotl xor(pow) | <<
local a = Num64.new(7, 8)
local b = Num64.new(9, 2)
print(vim.inspect(a + b))
