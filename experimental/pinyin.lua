#!/usr/bin/env -S nvim -ll

local function new_work(func)
  local start = vim.uv.now()
  vim.uv.new_work(func, function(filename)
    print(("==== %s used %fs ===="):format(filename, (vim.uv.now() - start) / 1000))
  end):queue()
end

new_work(function()
  print("Building Pinyin Syllables dict...")
  require("sime").DictTools.buildWith("db/sy.bin", "experimental/syllable.txt", { columns = { "text", "code" } })
  return "sy.bin"
end)

vim.uv.run()
