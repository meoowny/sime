local simeDebug = require("nime.utils.misc").simeDebug
local Bytes = require("nime.utils.bytes")
local LRUCache = require("nime.utils.cache")
local Datrie = require("nime.datrie.init")
local Iterator = require("nime.datrie.iter")

---@class Dict
---@field private key Datrie?
---@field private value Datrie?
---@field private dict_path string
---@field private dict_mode "f"|"r"|"w"
---@field candidate DatrieIterator?: all output items
local Dict = {}

---@param db_mode "f"|"r"|"w"
---@param dict_path string?
---@return Dict
function Dict.new(db_mode, dict_path)
  -- lazy loading
  return setmetatable({
    dict_path = dict_path,
    dict_mode = db_mode,
  }, { __index = Dict })
end

--- Load, close and dump ---------------------------------------- {{{2

local HEADER_SIZE = 4

---@private
function Dict:load()
  local file = io.open(self.dict_path or "trie.bin", "rb") or io.tmpfile()
  assert(file, "Cannot open file and tmpfile")
  local buffer_or_cache, keys_len, values_len, value_anchor
  if self.dict_mode == "r" or self.dict_mode == "w" then
    buffer_or_cache = file:read("*a") or ""
    keys_len = Bytes.parseInt(buffer_or_cache:sub(HEADER_SIZE * 4 + 1, HEADER_SIZE * 4 + 4)) or 0
    value_anchor = HEADER_SIZE + 2 * keys_len + 2
    values_len = Bytes.parseInt(buffer_or_cache:sub(value_anchor * 4 + 1, value_anchor * 4 + 4)) or 0
    file:close()
  else
    buffer_or_cache = LRUCache.new(file, 128)
    file:seek("set", HEADER_SIZE * 4)
    keys_len = Bytes.parseInt(file:read(4)) or 0
    value_anchor = HEADER_SIZE + 2 * keys_len + 2
    file:seek("set", value_anchor * 4)
    values_len = Bytes.parseInt(file:read(4)) or 0
  end
  self.key = Datrie.open(file, self.dict_mode, HEADER_SIZE, keys_len, buffer_or_cache)
  self.value = Datrie.open(file, self.dict_mode, value_anchor, values_len, buffer_or_cache)
  assert(self.key and self.value, "Lookup table open failed.")
  self.candidate = Iterator.new(self.key)
end

function Dict:close()
  if not (self.key and self.value) then return end
  self.key:close()
  self.value:close()
end

function Dict:build(key_value)
  if not (self.key and self.value) then self:load() end
  print("building values...")
  for _, value in ipairs(key_value.values) do
    self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  end
  print("building keys...")
  for _, key in ipairs(key_value.keys) do
    self:buildMap(key_value.map[key], key)
  end
  return self
end

function Dict:asyncBuildStep(key_value, timer, callback)
  if not (self.key and self.value) then self:load() end
  return asyncIpairsStep(key_value.values, timer, function (_, value)
    self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  end, function()
    print("building keys...")
    timer:start(0, 0, asyncIpairsStep(key_value.keys, timer, function(_, key)
      self:buildMap(key_value.map[key], key)
    end, callback))
  end)
end

function Dict:buildMap(map, key)
  local key_state = self.key:insert(Datrie.INITIAL_STATE, { (key .. ' '):byte(1, -1) })
  local value_set = {}
  for i, value in ipairs(map) do
    local value_state = self.value:walk(value)
    if value_state and not value_set[value_state] then
      value_set[value_state] = true
      -- 不能用注释内容，循环疑似被优化展开了
      local state = self.key:insertByte(key_state, i)--#self.key:getChildBytes(key_state))
      state = self.key:setLeafBase(state, -value_state, true)
    end
  end
end

-- TODO: 一个不完善的用户造词，在 Engine.newWord 处调用
function Dict:push(key, value)
  if not (self.key and self.value) then self:load() end
  local value_state = self.value:insert(Datrie.INITIAL_STATE, {value:byte(1, -1)})
  local key_state = self.key:insert(Datrie.INITIAL_STATE, { (key .. ' '):byte(1, -1) })
  local leaf_byte = 0
  while true do
    local leaf_state, byte = self.key:getNextChild(key_state, true, leaf_byte)
    if leaf_state and self.key:getBase(leaf_state) == value_state then
      break
    elseif byte then leaf_byte = byte + 1
    else
      key_state = self.key:insertByte(key_state, leaf_byte + 1)
      key_state = self.key:setLeafBase(key_state, -value_state, true)
      break
    end
  end
end

function Dict:dump(filename)
  if not (self.key and self.value) then self:load() end
  local file = io.open(filename or "trie.bin", "wb")
  if file == nil then return end
  local header = "DA\x00\x01U8\x42\x00ssssssss"
  assert(#header == HEADER_SIZE * 4, "Invalid header!")
  file:write(header)
  self.key:dump(file)
  self.value:dump(file)
  file:write("END") -- replace with checksum or CRC code
  file:close()
  print(("Dumped to %s!"):format(filename))
end

--- Application oriented functions ------------------------------ {{{2

function Dict:reset()
  self.candidate:clear()
end

function Dict:renewCandidate(ctx, input)
  -- lazy loading
  if not (self.key and self.value) then self:load() end
  simeDebug("walk to:", input or ctx.menu.input)
  local state = self.key:walk(input or ctx.menu.input)
  if state == nil then return end
  self.candidate:reroot(state)
  ctx:loadCandidate(self)
end

function Dict:refineCandidate(ctx, byte)
  self.candidate:reset():move(byte)
  ctx:loadCandidate(self)
end

function Dict:getValue(state)
  return string.char(unpack(self.value:getValue(state)))
end

return Dict
