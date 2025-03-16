#!/usr/bin/env -S nvim -ll
local dt = require("sime").DictTools

print("Building Chinese dict...")
dt.buildWith("db/cn.bin", "dicts/new-yulight.txt")

print("Building English dict...")
dt.buildWith("db/br.bin", "dicts/total.txt")

print("Building Test English dict...")
dt.buildWith("db/en.bin", {
  "dicts/rime_ice.en_private.dict.yaml",
  "dicts/rime_ice.en_ext.dict.yaml",
  "dicts/rime_ice.en.dict.yaml",
}, {
  columns = { "text", "code" },
  algebra = {
    -- 符号派生
    dt.derive("%+", "plus"),
    dt.derive("%.", "dot"),
    dt.derive("@", "at"),
    dt.derive("-", "hyphen"),
    dt.derive("#", "hash"),
    dt.derive("#", "number"),
    dt.derive("#", "sharp"),
    dt.derive("/", "slash"),
    dt.derive("&", "and"),
    dt.derive("%%", "percent"),
    -- 转小写，去除所有非字母/数字开头的词和词中间的非字母/数字符号
    dt.derive("[^a-zA-Z0-9]", ""),
    dt.erase("^[^a-zA-Z0-9].+$"),
    dt.xform(".+", string.lower),
  }
})

print("Building Test Chinese dict...")
dt.buildWith("db/zh.bin", {
  "dicts/yulight_sc.quick_patch.dict.yaml",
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
