#!/usr/bin/env -S nvim -ll

local dict = require("nime.dict.builder")
local Engine = require("nime.engine.init")

if arg[1] or not vim.fn then
  if #arg >= 3 and ("dump"):match(arg[1]) then
    print("building key-value set...")
    dict.buildWith(arg[2], arg[3])
  elseif arg[2] and ("translate"):match(arg[1]) then
    local im = Engine.new({
      zh = {db_path = arg[3] or "../db/zh.bin", db_mode="f"},
      en = {db_path = arg[4] or "../db/en.bin", db_mode="f"},
    })
    local menu, result = im:getMenu(), ""
    for ch in arg[2]:gmatch(".") do
      im:processKey(ch)
      if menu.confirm then
        result = result .. (menu.output or ch)
      end
    end

    local display = menu.display
    if #display == 0 then print(result) end
    for _, cand in ipairs(display) do
      print(result .. cand.text)
    end
  end
end
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
