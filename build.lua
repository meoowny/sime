#!/usr/bin/env -S nvim -ll
local sime = require "sime"
local Dict = sime.Dict
local KeyValueSet = sime.KeyValueSet

print("Building Chinese dict...")
-- TODO: 自编码
Dict.new("w"):build(
  KeyValueSet.new()
    :load("new-yulight.txt")
    :build()
):dump("db/trie.bin")

print("Building English dict...")
Dict.new("w"):build(
  KeyValueSet.new()
    :load("total.txt")
    :build()
):dump("db/en.bin")
