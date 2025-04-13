local uv = vim.uv
local client = uv.new_pipe(false)
if not client then return end
client:connect("/tmp/sock.test.sime", function()
  client:read_start(function(err, data)
    _ = err
    if data then
      print("Received:", data)
      client:close()
    end
  end)
end)

uv.run()
