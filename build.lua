#!/usr/bin/env -S nvim -ll
local sime = require "sime"
local Dict = sime.Dict
local KeyValueSet = sime.KeyValueSet

print("Building Chinese dict...")
Dict.new("w"):build(
  KeyValueSet.new()
    :load("dicts/new-yulight.txt")
    :build()
):dump("db/trie.bin")

print("Building English dict...")
Dict.new("w"):build(
  KeyValueSet.new()
    :load("dicts/total.txt")
    :build()
):dump("db/en.bin")

print("Building Test English dict...")
Dict.new("w"):build(
  KeyValueSet.new()
    -- TODO: xform for KeyValueSet
    :load("dicts/rime_ice.en_private.dict.yaml", { key_first = false, handle_key = true })
    :load("dicts/rime_ice.en_ext.dict.yaml", { key_first = false, handle_key = true })
    :load("dicts/rime_ice.en.dict.yaml", { key_first = false, handle_key = true })
    :build()
):dump("db/test.bin")

print("Building Test Chinese dict...")
Dict.new("w"):build(
  KeyValueSet.new()
    :load("dicts/yulight_sc.quick.dict.yaml", { key_first = false, head_tail = "..." })
    :load("dicts/yulight.full.dict.yaml", { key_first = false, head_tail = "..." })
    :load("dicts/yuhao.private.dict.yaml", { key_first = false, head_tail = "...", auto_encode = true })
    :load("dicts/yulight_sc.words.dict.yaml", { key_first = false, head_tail = "..." })
    :load("dicts/yulight_tc.words.dict.yaml", { key_first = false, head_tail = "..." })
    -- :load("dicts/yulight_sc.words_literature.dict.yaml", { key_first = false, head_tail = "..." })
    -- :load("dicts/yulight_tc.words_literature.dict.yaml", { key_first = false, head_tail = "..." })
    :load("dicts/yuhao.symbols.dict.yaml", { key_first = false, head_tail = "..." })
    :load("dicts/yuhao.extended.dict.yaml", { key_first = false, head_tail = "...", auto_encode = true })
    :build()
):dump("db/cn.bin")

