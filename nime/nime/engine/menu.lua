---@class Menu
---@field input string
---@field selected_candidate integer
---@field display Candidate[]: items to be displayed, include items to be selected and input chars.
---@field is_composing boolean
---@field output string?: nil for origin input and '' for empty output, when confirm is true the output is written on the screen
---@field confirm boolean: whether the output should be written.
---@field page_offset integer: work with display and candidate, which range of candidate items will be displayed
local Menu = {}

function Menu.new()
  return setmetatable({
    input = '',
    is_composing = false,
    selected_candidate = 1,
    display = {},
    output = '',
    confirm = false,
    page_offset = 0,
  }, { __index = Menu })
end

function Menu:resetOutput()
  self.output, self.confirm = '', false
end

function Menu:reset()
  self.input, self.is_composing, self.selected_candidate = '', false, 1
  self.page_offset = 0
  for k = 1, #self.display do self.display[k] = nil end
end

---@param idx integer
---@return Candidate?
function Menu:getCandidate(idx)
  if idx then
    return self.display[idx]
  else
    return self.display[self.selected_candidate] or self.display[#self.display]
  end
end

function Menu:backspace()
  if #self.input > 1 then
    self.input = self.input:sub(1, -2)
    self.selected_candidate = 1
    return true
  end
  return false
end

---@param dict Dict
---@param ctx Context
function Menu:navigate(dict, ctx, is_forward)
  local display_len = #self.display
  if is_forward then
    if self.selected_candidate < display_len then
      self.selected_candidate = self.selected_candidate + 1
    elseif self:page(dict, ctx, true) then
      self.selected_candidate = 1
    end
  else
    if self.selected_candidate > 1 then
      if self.selected_candidate <= display_len then
        self.selected_candidate = self.selected_candidate - 1
      elseif display_len > 1 then
        self.selected_candidate = display_len - 1
      elseif display_len == 1 then
        self.selected_candidate = 1
      end
    elseif self:page(dict, ctx, false) then
      self.selected_candidate = #self.display
    end
  end
end

---@param dict Dict
---@param ctx Context
---@param is_up boolean
function Menu:page(dict, ctx, is_up)
  if is_up and not dict.candidate:isConsumed() then
    self.page_offset = self.page_offset + ctx.page_size
    ctx:loadCandidate(dict)
    return true
  elseif not is_up and self.page_offset > 0 then
    self.page_offset = self.page_offset - ctx.page_size
    -- TODO: use buffer to optimize
    dict.candidate:reset():skip(self.page_offset)
    ctx:loadCandidate(dict)
    return true
  end
  return false
end

return Menu
