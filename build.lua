#!/usr/bin/env -S nvim -ll
local dict = require("sime").Dict

print("Building Chinese dict...")
dict.buildWith("db/zh.bin", "dicts/new-yulight.txt")

print("Building English dict...")
dict.buildWith("db/en.bin", "dicts/total.txt")

print("Building Test English dict...")
dict.buildWith("db/br.bin", {
  "dicts/rime_ice.en_private.dict.yaml",
  "dicts/rime_ice.en_ext.dict.yaml",
  "dicts/rime_ice.en.dict.yaml",
}, {
  columns = { "text", "code" },
  algebra = {
    dict.xform(".+", string.lower),
    dict.derive("[^a-zA-Z0-9]", ""),
  }
})

print("Building Test Chinese dict...")
dict.buildWith("db/cn.bin", {
  "dicts/yulight_sc.quick.dict.yaml",
  "dicts/yulight.full.dict.yaml",
  "dicts/yulight.ext_full.dict.yaml",
  "dicts/yuhao.private.dict.yaml",
  "dicts/yulight_sc.words.dict.yaml",
  "dicts/yulight_tc.words.dict.yaml",
  -- "dicts/yulight_sc.words_literature.dict.yaml",
  -- "dicts/yulight_tc.words_literature.dict.yaml",
  "dicts/yuhao.symbols.dict.yaml",
  "dicts/yuhao.extended.dict.yaml",
}, { columns = { "text", "code" }, read_from = "...", common_charset = "dicts/charsets.txt", auto_encode = true })
