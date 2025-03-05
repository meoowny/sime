#!/usr/bin/env -S nvim -ll
local buildDict = require("sime").Dict.buildWith

print("Building Chinese dict...")
buildDict("db/zh.bin", "dicts/new-yulight.txt")

print("Building English dict...")
buildDict("db/en.bin", "dicts/total.txt")

print("Building Test English dict...")
buildDict("db/br.bin", {
  -- TODO: xform for KeyValueSet
  "dicts/rime_ice.en_private.dict.yaml",
  "dicts/rime_ice.en_ext.dict.yaml",
  "dicts/rime_ice.en.dict.yaml",
}, { value_first = true, handle_key = true })

print("Building Test Chinese dict...")
buildDict("db/cn.bin", {
  "dicts/yulight_sc.quick.dict.yaml",
  "dicts/yulight.full.dict.yaml",
  "dicts/yulight.ext_full.dict.yaml",
  { "dicts/yuhao.private.dict.yaml",  { auto_encode = true } },
  "dicts/yulight_sc.words.dict.yaml",
  "dicts/yulight_tc.words.dict.yaml",
  -- "dicts/yulight_sc.words_literature.dict.yaml",
  -- "dicts/yulight_tc.words_literature.dict.yaml",
  "dicts/yuhao.symbols.dict.yaml",
  { "dicts/yuhao.extended.dict.yaml", { auto_encode = true } },
}, { value_first = true, read_from = "...", common_charset = "dicts/charsets.txt" })
