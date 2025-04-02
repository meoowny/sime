---@class DATrieZip
local DATrieZip = { HEADER_SIZE = 16, TAIL = "TRIE" }

function DATrieZip.process(src, dst, fn)
  local fin = io.open(src, "rb")
  if not fin then return end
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
  local buffer, last_byte, count
  while true do
    local current = fin:read(4)
    if current == DATrieZip.TAIL then break end
    local byte = current:byte(2)
    if byte ~= last_byte or count >= 0xff then
      -- last_byte 为 nil 即为第一轮循环，在下面初始化相关变量
      _ = last_byte and fout:write(string.char(count, last_byte), buffer)
      buffer = current:sub(3, 4)
      count = 0
    else
      buffer = buffer .. current:sub(3, 4)
      count = count + 1
    end
    last_byte = byte
  end
  assert(buffer and buffer ~= '' and last_byte)
  fout:write(string.char(count, last_byte), buffer)
end

function DATrieZip.decompress(fin, fout)
  while true do
    local current = fin:read(4)
    if current == DATrieZip.TAIL then break end
    local count, byte = current:byte(1, 2)
    local high = byte >= 0xf0 and 0xff or 0x00
    fout:write(string.char(high, byte), current:sub(3, 4))
    for _ = 1, count do
      fout:write(string.char(high, byte), fin:read(2))
    end
  end
end

DATrieZip.process("./db/zh.bin", "./db/new-zh.bin", DATrieZip.compress)
DATrieZip.process("./db/en.bin", "./db/new-en.bin", DATrieZip.compress)
DATrieZip.process("./db/py.bin", "./db/new-py.bin", DATrieZip.compress)
DATrieZip.process("./db/new-zh.bin", "./db/ori-zh.bin", DATrieZip.decompress)
