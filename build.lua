#!/usr/bin/env -S nvim -ll
local sime = require "sime"
local Dict = sime.Dict
local KeyValueSet = sime.KeyValueSet

local function buildDict(filename, dicts)
  local set = KeyValueSet.new()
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

print("Building Chinese dict...")
buildDict("db/zh.bin", "dicts/new-yulight.txt")

print("Building English dict...")
buildDict("db/en.bin", "dicts/total.txt")

print("Building Test English dict...")
buildDict("db/br.bin", {
  -- TODO: xform for KeyValueSet
  { "dicts/rime_ice.en_private.dict.yaml", { key_first = false, handle_key = true } },
  { "dicts/rime_ice.en_ext.dict.yaml",     { key_first = false, handle_key = true } },
  { "dicts/rime_ice.en.dict.yaml",         { key_first = false, handle_key = true } },
})

print("Building Test Chinese dict...")
buildDict("db/cn.bin", {
  { "dicts/yulight_sc.quick.dict.yaml", { key_first = false, read_from = "..." } },
  { "dicts/yulight.full.dict.yaml",     { key_first = false, read_from = "..." } },
  { "dicts/yuhao.private.dict.yaml",    { key_first = false, read_from = "...", auto_encode = true } },
  { "dicts/yulight_sc.words.dict.yaml", { key_first = false, read_from = "..." } },
  { "dicts/yulight_tc.words.dict.yaml", { key_first = false, read_from = "..." } },
  -- {"dicts/yulight_sc.words_literature.dict.yaml", { key_first = false, read_from = "..." }},
  -- {"dicts/yulight_tc.words_literature.dict.yaml", { key_first = false, read_from = "..." }},
  { "dicts/yuhao.symbols.dict.yaml",    { key_first = false, read_from = "..." } },
  { "dicts/yuhao.extended.dict.yaml",   { key_first = false, read_from = "...", auto_encode = true } },
})
