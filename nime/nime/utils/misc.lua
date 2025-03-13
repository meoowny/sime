local Utf8 = require("nime.utils.utf8")

---@enum KeyCode
local KeyCode = {
  Left = '\02',
  Right = '\06',
  Up = '\016',
  Down = '\014',
  Esc = '\027',
  Delete = '\b',
  Tab = '\t',
  Cr = '\n',
}

local function sortAndUniquifyTable(tbl)
  if type(tbl) ~= "table" then return end
  table.sort(tbl)
  local slow, len = 1, #tbl
  for fast = 2, len do
    if tbl[slow] ~= tbl[fast] then
      tbl[slow + 1] = tbl[fast]
      slow = slow + 1
    end
  end
  for i = slow + 1, len do
    tbl[i] = nil
  end
end

local function hasUncommonChar(word, charset)
  for _, ch in Utf8.readStr(word) do
    if not charset[ch] then return true end
  end
  return false
end

local function postponeUncommonWord(tbl, charset)
  local is_uncommon_word, start = {}, nil
  for i, word in ipairs(tbl) do
    is_uncommon_word[i] = hasUncommonChar(word, charset)
    start = start or is_uncommon_word[i] and i or nil
  end
  if not start then return end
  local len, slow = #tbl, start
  for fast = start + 1, len do
    if not is_uncommon_word[fast] then
      for i = fast - 1, slow, -1 do
        tbl[i], tbl[i+1] = tbl[i+1], tbl[i]
        is_uncommon_word[i], is_uncommon_word[i+1] = is_uncommon_word[i+1], is_uncommon_word[i]
      end
      slow = slow + 1
    end
  end
end

local function asyncIpairsStep(tbl, timer, block, callback)
  local getVar, t, i = ipairs(tbl)
  local function run_step()
    local idx, var = getVar(t, i)
    i = idx
    if i then
      block(i, var)
      timer:start(0, 0, run_step)
    else
      callback()
    end
  end
  return run_step
end

local function simeDebug(...)
  local message = table.concat({...}, '\t')
  local f = io.open("ime.log", "a")
  if f then
    f:write(message, '\n')
    f:close()
  end
end

return {
  KeyCode = KeyCode,
  sortAndUniquifyTable = sortAndUniquifyTable,
  postponeUncommonWord = postponeUncommonWord,
  asyncIpairsStep = asyncIpairsStep,
  simeDebug = simeDebug,
  NoopOperator = function() end,
}
