local M = {}

local Handler = {}
Handler.__index = Handler

function Handler.new(im)
  return setmetatable({ im = im }, Handler)
end

function Handler:input(ch)
  local output = self.im(ch)
  return output
end

function M.omni(findstart, base)
  if findstart == 1 then
    return vim.fn.col(".") - 2
  else
    local str = base or "{none}"
    return { "test", "omni" .. str }
  end
end

return M
