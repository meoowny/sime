local wordBreak = require "word_break"

local input = "gexindeceshiduizhegexindeshurufaeryandequanceshihaishikeyidezhegesuduguandianshihaode"

local function bw2(str)
  local breaks = wordBreak(str, false, true)
  local stack = { { anchor = 1, index = 1 } }
  local result = {}
  print(vim.inspect(breaks))
  local wrapped_bw_incur = coroutine.wrap(function()
    while #stack > 0 do
      local top = stack[#stack]

      if top.anchor == stack.last_anchor then
        table.remove(result)
      end
      local break_len = #breaks[top.anchor]
      if top.index > break_len then
        table.remove(stack)
        stack.last_anchor = stack[#stack] and stack[#stack].anchor
      else
        local tail = breaks[top.anchor][break_len - top.index + 1]
        stack.last_anchor = top.anchor
        table.insert(result, str:sub(top.anchor, tail))

        top.index = top.index + 1
        if tail < #str then
          table.insert(stack, { anchor = tail + 1, index = 1 })
        elseif tail == #str then
          coroutine.yield(result)
        end
      end
    end
  end)
  return wrapped_bw_incur
end

local function bw(str)
  local breaks = wordBreak(str, false)
  local stack = { { tail = #str, a = '', index = 1 } }
  local result = {}
  print(vim.inspect(breaks))
  return coroutine.wrap(function()
    while #stack > 0 do
      local top = stack[#stack]

      if top.tail == stack.last_tail then
        table.remove(result, 1)
      end
      if top.index > #breaks[top.tail] then
        table.remove(stack)
        stack.last_tail = stack[#stack] and stack[#stack].tail
      else
        local head = breaks[top.tail][top.index]
        stack.last_tail = top.tail
        table.insert(result, 1, str:sub(head, top.tail))

        top.index = top.index + 1
        if head > 1 then
          table.insert(stack, { tail = head - 1, a = top.a .. ' ', index = 1 })
        elseif head == 1 then
          coroutine.yield(result)
        end
      end
    end
  end)
end

local LoopIter = {}

function LoopIter.new(iter)
  local tbl = {
    iter = iter,
    is_consumed = false,
    buffer = {},
    current_index = 0,
  }
  return setmetatable(tbl, {
    __index = LoopIter,
    __call = LoopIter.next,
  })
end

function LoopIter:next()
  ::consumed::
  if self.is_consumed then
    self.current_index = self.current_index % #self.buffer + 1
    return self.buffer[self.current_index]
  else
    local result = self.iter()
    if result == nil then
      self.is_consumed = true
      goto consumed
    end
    result = table.concat(result, ',')
    self.current_index = self.current_index + 1
    table.insert(self.buffer, result)
    return result
  end
end

local function manBreak(str, use_trie)
  -- TODO: manual split words
  local slice = vim.split(str, "'")
  return (use_trie and bw2 or bw)(slice[1])
end

for k in manBreak(input, true) do
  print(table.concat(k, ','))
end

local i = 0
for k in LoopIter.new(manBreak("ceshi")) do
  print(k)
  i = i + 1
  if i > 5 then break end
end
