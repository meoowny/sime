local uv = vim.uv
-- 使用管道场景受限，考虑 TCP 服务器，但网络协议解析可能带来额外开销
local pipe = uv.new_pipe(false)

local socket_path = "/tmp/sock.test.sime"
pipe:bind(socket_path)

pipe:listen(128, function()
  print("New Client!")
  local client = uv.new_pipe(false)
  pipe:accept(client)
  client:write("hello!\n")
  client:close()
  print("Client Closed!")
end)

local function cleanup()
  pipe:close()
  os.remove(socket_path)
end

uv.signal_start(uv.new_signal(), "sigint", function()
  cleanup()
  uv.stop()
end)

uv.signal_start(uv.new_signal(), "sigterm", function()
  cleanup()
  uv.stop()
end)

uv.run()
