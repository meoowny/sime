local Dict = require("nime.dict.init")
local KeyValueSet = require("nime.dict.key_value_set")

local Builder = {}

function Builder.buildWith(filename, dicts, opts)
  local set = KeyValueSet.new(opts)
  if type(dicts) == "string" then
    set:load(dicts)
  elseif type(dicts) == "table" then
    for _, dict in ipairs(dicts) do
      if type(dict) == "string" then
        set:load(dict)
      elseif type(dict) == "table" then
        set:load(dict[1], dict[2])
      end
    end
  end
  Dict.new("w"):build(set:build()):dump(filename)
end

-- 处理码表中的码，code(pattern) -> new code(repl)
-- fuzz 和 abbrev 不予实现
local function generateOnceAlgebra(handler)
  return function(code)
    local not_consumed = true
    return function()
      if not_consumed then
        not_consumed = false
        return handler(code)
      end
    end
  end
end

function Builder.xform(pattern, repl)
  return generateOnceAlgebra(function(code)
    return code:gsub(pattern, repl)
  end)
end

function Builder.derive(pattern, repl)
  return function(code)
    local i = 0
    return function()
      i = i + 1
      if i == 1 then
        return code
      elseif i == 2 then
        local new_code = code:gsub(pattern, repl)
        return new_code ~= code and new_code or nil
      end
    end
  end
end

function Builder.xlit(pattern, repl)
  local map, repl_iter = {}, repl:gmatch(".")
  for char in pattern:gmatch(".") do
    map[char] = repl_iter()
  end
  return generateOnceAlgebra(function(code)
    for p, r in pairs(map) do
      code = code:gsub(p, r)
    end
    return code
  end)
end

function Builder.erase(pattern)
  return generateOnceAlgebra(function(code)
    return not code:match(pattern) and code or nil
  end)
end

return Builder
