local misc = require("nime.utils.misc")
local sortAndUniquifyTable = misc.sortAndUniquifyTable
local postponeUncommonWord = misc.postponeUncommonWord
local Utf8 = require("nime.utils.utf8")

---@class KeyValueSet
---@field keys string[]
---@field values string[]
---@field map table<string, string[]>
---@field reverse_map table<string, string>
---@field opts table<string, any>
local KeyValueSet = {}

function KeyValueSet.new(opts)
  return setmetatable({
    keys = {},
    values = {},
    map = {},
    reverse_map = {},
    opts = opts or {},
  }, { __index = KeyValueSet })
end

function KeyValueSet:updateReverse(key, value)
  local key_len = #key
  if Utf8.strLen(value) == 1 and key_len >= 3
    and (not self.reverse_map[value] or #self.reverse_map[value] < key_len) then
      self.reverse_map[value] = key
  end
end

function KeyValueSet:encode(word)
  local codes = {}
  for _, ch in Utf8.readStr(word) do
    local code = self.reverse_map[ch]
    if code == nil then return nil end
    table.insert(codes, code)
  end
  local len = #codes
  -- TODO: 自定义编码规则
  if len == 1 then return codes[1]
  elseif len == 2 then return codes[1]:sub(1, 2) .. codes[2]:sub(1, 2)
  elseif len == 3 then return codes[1]:sub(1, 1) .. codes[2]:sub(1, 1) .. codes[3]:sub(1, 2)
  elseif len > 3 then return codes[1]:sub(1, 1) .. codes[2]:sub(1, 1) .. codes[3]:sub(1, 1) .. codes[len]:sub(1, 1)
  else return nil
  end
end

local function getColumns(iter, order)
  local columns = {}
  for _, name in ipairs(order) do
    columns[name] = iter()
  end
  -- 文字、编码、权重、造词码、其他
  return columns.text, columns.code, columns.weight, columns.stem, columns.other
end

function KeyValueSet:pushLine(line, skipped_head, opts)
  if not skipped_head then
    return line == opts.read_from
  elseif line:match("^#") then return true
  end
  local text, code, weight, stem, other = getColumns(line:gmatch("[^\t]+"), opts.columns)
  _, _ = weight, other -- TODO: 权重、其他
  if text == nil or code == nil then
    if text ~= nil and opts.auto_encode then
      self:push(self:encode(text), text)
    end
  elseif opts.algebra then
    local codes = { code }
    for _, algebra in ipairs(opts.algebra) do
      for _ = 1, #codes do
        local c = table.remove(codes, 1)
        for new_code in algebra(c) do
          table.insert(codes, new_code)
        end
      end
    end
    for _, c in ipairs(codes) do
      self:updateReverse(stem or c, text)
      self:push(c, text)
    end
  else
    self:updateReverse(stem or code, text)
    self:push(code, text)
  end
  return true
end

function KeyValueSet:load(filename, opts)
  opts = opts or {}
  for k, v in pairs(self.opts) do
    opts[k] = opts[k] or v
  end
  local skiped_head = not opts.read_from
  opts.columns = opts.columns or { "code", "text" }
  for line in io.lines(filename) do
    skiped_head = self:pushLine(line, skiped_head, opts)
  end
  return self
end

function KeyValueSet:asyncLoadStep(filename, opts, timer, callback)
  local skipped_head = not (opts and opts.read_from)
  local getNextLine = io.lines(filename)
  local function run_step()
    local line = getNextLine()
    if line then
      skipped_head = self:pushLine(line, skipped_head, opts)
      timer:start(0, 0, run_step)
    else
      callback()
    end
  end
  return run_step
end

function KeyValueSet:push(key, value)
  if not self.map[key] then
    self.map[key] = {}
  end
  table.insert(self.map[key], value)
  table.insert(self.keys, key)
  table.insert(self.values, value)
  return self
end

function KeyValueSet:build()
  sortAndUniquifyTable(self.keys)
  sortAndUniquifyTable(self.values)
  if self.opts.common_charset then
    local set = {}
    for line in io.lines(self.opts.common_charset) do
      set[line] = true
    end
    for _, tbl in pairs(self.map) do
      postponeUncommonWord(tbl, set)
    end
  end
  return self
end

return KeyValueSet
