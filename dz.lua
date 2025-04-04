local Object = {}
function Object:init() end

local function Class(static_members, parent)
  local class = static_members or {}
  class.__index = class
  local meta_class = { __index = parent or Object }
  class.mt = meta_class -- 用于优化 __call，如 Num64 处可以减少一次 init 调用
  function meta_class:__call(...)
    local obj = setmetatable({}, class)
    obj:init(...)
    return obj
  end
  return setmetatable(class, meta_class)
end

local FileCompressor = Class()

function FileCompressor:init(file)
  self.file = file
end

function FileCompressor:writeAll(data)
  local len = #data
  if len % 4 ~= 0 then return end
  for i = 1, len, 4 do
    self:write(data:sub(i, i + 3))
  end
end

function FileCompressor:write(dumped_num)
  if #dumped_num > 4 then return self:writeAll(dumped_num) end
  if dumped_num == "TRIE" then return end
  local byte = dumped_num:byte(2)
  if byte ~= self.last_byte or self.count >= 0xff then
    _ = self.last_byte and self.file:write(string.char(self.count, self.last_byte), self.buffer)
    self.buffer = dumped_num:sub(3, 4)
    self.count = 0
  else
    self.buffer = self.buffer .. dumped_num:sub(3, 4)
    self.count = self.count + 1
  end
  self.last_byte = byte
  return true
end

function FileCompressor:flush()
  if self.buffer and self.buffer ~= '' and self.last_byte then
    self.file:write(string.char(self.count, self.last_byte), self.buffer)
    self.buffer, self.last_byte, self.count = nil, nil, nil
  end
end

local FileDecompressor = Class()

function FileDecompressor:init(file)
  self.file = file
  self.count = 0
end

-- INFO: 试用，未出现出 sime.lua 中
function FileDecompressor:readOneTo(writer)
  if self.count > 0 then
    writer:write(self.header, self.file:read(2))
    self.count = self.count - 1
  else
    local current = self.file:read(4)
    if current and current == "TRIE" then return end
    local count, byte = current:byte(1, 2)
    local high = byte >= 0x80 and 0xff or 0x00
    self.count, self.header = count, string.char(high, byte)
    writer:write(self.header, current:sub(3, 4))
  end
  return true
end

function FileDecompressor:readAllTo(writer)
  for _ = 1, self.count do
    writer:write(self.header, self.file:read(2))
  end
  self.count = 0
  local fin = self.file
  while true do
    local current = fin:read(4)
    if current and current == "TRIE" then break end
    local count, byte = current:byte(1, 2)
    local high = byte >= 0x80 and 0xff or 0x00
    local header = string.char(high, byte)
    writer:write(header, current:sub(3, 4))
    for _ = 1, count do
      writer:write(header, fin:read(2))
    end
  end
end

---@class DATrieZip
local DATrieZip = { HEADER_SIZE = 16, TAIL = "TRIE" }

function DATrieZip.process(src, dst, fn)
  local fin = io.open(src, "rb")
  if not fin then return end
  -- local fout = io.tmpfile()
  local fout = io.open(dst, "wb")
  if not fout then return fin:close() end

  fout:write(fin:read(DATrieZip.HEADER_SIZE)) -- HEADER(with hash to origin data)

  fn(fin, fout)

  fout:write(DATrieZip.TAIL)
  fout:flush()

  fin:close()
  fout:close()
end

function DATrieZip.compress(fin, fout)
  local writer = FileCompressor(fout)
  writer:write(fin:read("*a"))
  -- while writer:write(fin:read(4)) do end
  writer:flush()
end

function DATrieZip.decompress(fin, fout)
  local reader = FileDecompressor(fin)
  -- while reader:readOneTo(fout) do end
  reader:readAllTo(fout)
end

DATrieZip.process("./db/zh.bin", "./db/new-zh.bin", DATrieZip.compress)
DATrieZip.process("./db/en.bin", "./db/new-en.bin", DATrieZip.compress)
DATrieZip.process("./db/py.bin", "./db/new-py.bin", DATrieZip.compress)
DATrieZip.process("./db/new-zh.bin", "./db/ori-zh.bin", DATrieZip.decompress)
