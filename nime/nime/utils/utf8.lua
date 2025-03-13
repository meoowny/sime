local Utf8 = {}

function Utf8.charLen(str, start)
  local byte = str:byte(start)
  if byte == nil then return nil
  elseif byte >= 0xf8 then return nil
  elseif byte >= 0xf0 then return 4
  elseif byte >= 0xe0 then return 3
  elseif byte >= 0xc0 then return 2
  elseif byte >= 0x80 then return nil
  else return 1
  end
end

function Utf8.strLen(str, start, tail)
  start = start or 1
  tail = tail or #str
  local i, cnt = start, 0
  while i <= tail do
    local len = Utf8.charLen(str, i)
    if len == nil then break end
    cnt = cnt + 1
    i = i + len
  end
  return cnt
end

function Utf8.readStr(str, start, tail)
  start = start or 1
  tail = tail or #str
  local cur, i = start, 0

  return function()
    if cur > tail then return end
    local len = Utf8.charLen(str, cur)
    if len == nil or cur + len - 1 > tail then return end
    local s = str:sub(cur, cur + len - 1)
    cur = cur + len
    i = i + 1
    return i, s
  end
end

return Utf8
