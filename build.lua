#!/usr/bin/env -S nvim -ll
local sime = require "sime"
local Dict = sime.Dict
local KeyValueSet = sime.KeyValueSet

print("Building Chinese dict...")
-- TODO: 自编码
-- TODO: xform for KeyValueSet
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
    :load("dicts/rime_ice.en_private.dict.yaml", { key_first = false, handle_key = true })
    :load("dicts/rime_ice.en_ext.dict.yaml", { key_first = false, handle_key = true })
    :load("dicts/rime_ice.en.dict.yaml", { key_first = false, handle_key = true })
    :build()
):dump("db/test.bin")

