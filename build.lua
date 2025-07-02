#!/usr/bin/env -S nvim -ll

local function new_work(func)
  local start = vim.uv.now()
  vim.uv.new_work(func, function(filename)
    print(("==== %s used %fs ===="):format(filename, (vim.uv.now() - start) / 1000))
  end):queue()
end

new_work(function()
  print("Building Chinese dict...")
  require("sime").DictTools.buildWith("db/cn.bin", "dicts/new-yulight.txt", { compress = true })
  return "cn.bin"
end)

new_work(function()
  print("Building English dict...")
  require("sime").DictTools.buildWith("db/br.bin", "dicts/total.txt", { compress = true })
  return "br.bin"
end)

new_work(function()
  print("Building Chinese dict...")
  require("sime").DictTools.buildWith("db/cell.bin", "dicts/user.txt", { compress = true })
  return "cell.bin"
end)

new_work(function()
  local dt = require("sime").DictTools
  print("Building Test English dict...")
  dt.buildWith("db/en.bin", {
    "dicts/rime_ice.en_private.dict.yaml",
    "dicts/rime_ice.en_ext.dict.yaml",
    "dicts/rime_ice.en.dict.yaml",
  }, {
    compress = true,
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
  return "en.bin"
end)

new_work(function()
  local dt = require("sime").DictTools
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
    },
    { columns = { "text", "code" }, read_from = "...", common_charset = "dicts/charsets.txt", auto_encode = true },
    {
      filename = "db/py.bin",
      dicts = {
        "dicts/custom_simple.dict.yaml",
        "dicts/rime_ice.8105.dict.yaml",
        "dicts/rime_ice.41448.dict.yaml",
        { "dicts/rime_ice.base.dict.yaml", { initial_quality = 1.5 } },
        "dicts/rime_ice.ext.dict.yaml",
        "dicts/other_kaomoji.dict.yaml",
        "dicts/rime_ice.others.dict.yaml",
        { "dicts/yuhao_pinyin.dict.yaml",  { initial_quality = .5 } },
      },
      opts = {
        compress = true,
        by_weight = true,
        columns = { "text", "code", "weight" },
        algebra = {
          -- Lua 正则的一些坑： https://www.cnblogs.com/meamin9/p/4502461.html
          dt.erase("^xx$"),
          dt.erase(" xx$"),
          dt.erase("^xx "),
          dt.erase(" xx "),
          dt.derive("^([jqxy])u$", "%1v"),
          dt.derive(" ([jqxy])u$", " %1v"),
          dt.derive("^([jqxy])u ", "%1v "),
          dt.derive(" ([jqxy])u ", " %1v "),
          -- dt.derive("^([aoe])([ioun])$", "%1%1%2"),
          -- dt.derive(" ([aoe])([ioun])$", " %1%1%2"),
          -- dt.derive("^([aoe])([ioun]) ", "%1%1%2 "),
          -- dt.derive(" ([aoe])([ioun]) ", " %1%1%2 "),
          dt.xform("^([aoe])(ng)$", "%1%1%2"),
          dt.xform("^([aoe])(ng) ", "%1%1%2 "),
          dt.xform(" ([aoe])(ng)$", " %1%1%2"),
          dt.xform(" ([aoe])(ng) ", " %1%1%2 "),
          dt.xform("^([aoe])$", "%1%1"),
          dt.xform("^([aoe]) ", "%1%1 "),
          dt.xform(" ([aoe])$", " %1%1"),
          dt.xform(" ([aoe]) ", " %1%1 "),
          dt.xform("iu$", "Q"),
          dt.xform("iu ", "Q "),
          dt.xform("(%S)ei$", "%1W"),
          dt.xform("(%S)ei ", "%1W "),
          dt.xform("uan$", "R"),
          dt.xform("uan ", "R "),
          dt.xform("[uv]e$", "T"),
          dt.xform("[uv]e ", "T "),
          dt.xform("un$", "Y"),
          dt.xform("un ", "Y "),
          dt.xform("^sh", "U"),
          dt.xform(" sh", " U"),
          dt.xform("^ch", "I"),
          dt.xform(" ch", " I"),
          dt.xform("^zh", "V"),
          dt.xform(" zh", " V"),
          dt.xform("uo$", "O"),
          dt.xform("uo ", "O "),
          dt.xform("ie$", "P"),
          dt.xform("ie ", "P "),
          dt.xform("i?ong$", "S"),
          dt.xform("i?ong ", "S "),
          dt.xform("uai$", "K"),
          dt.xform("uai ", "K "),
          dt.xform("ing$", "K"),
          dt.xform("ing ", "K "),
          dt.xform("(%S)ai$", "%1D"),
          dt.xform("(%S)ai ", "%1D "),
          dt.xform("(%S)en$", "%1F"),
          dt.xform("(%S)en ", "%1F "),
          dt.xform("(%S)eng$", "%1G"),
          dt.xform("(%S)eng ", "%1G "),
          dt.xform("[iu]ang$", "L"),
          dt.xform("[iu]ang ", "L "),
          dt.xform("(%S)ang$", "%1H"),
          dt.xform("(%S)ang ", "%1H "),
          dt.xform("ian$", "M"),
          dt.xform("ian ", "M "),
          dt.xform("(%S)an$", "%1J"),
          dt.xform("(%S)an ", "%1J "),
          dt.xform("(%S)ou$", "%1Z"),
          dt.xform("(%S)ou ", "%1Z "),
          dt.xform("[iu]a$", "X"),
          dt.xform("[iu]a ", "X "),
          dt.xform("iao$", "N"),
          dt.xform("iao ", "N "),
          dt.xform("(%S)ao$", "%1C"),
          dt.xform("(%S)ao ", "%1C "),
          dt.xform("ui$", "V"),
          dt.xform("ui ", "V "),
          dt.xform("in$", "B"),
          dt.xform("in ", "B "),
          dt.xlit("QWRTYUIOPSDFGHJKLZXCVBNM", "qwrtyuiopsdfghjklzxcvbnm"),
          dt.xform(" ", ""),  -- TODO: delimiter
        }
      }
    }
  )
  return "zh.bin"
end)

-- new_work(function()
--   local dt = require("sime").DictTools
--   print("Building Test Pinyin dict...")
--   dt.buildWith("db/py-zh.bin", {
--       "dicts/custom_simple.dict.yaml",
--       "dicts/rime_ice.8105.dict.yaml",
--       "dicts/rime_ice.41448.dict.yaml",
--       { "dicts/rime_ice.base.dict.yaml", { initial_quality = 1.5 } },
--       "dicts/rime_ice.ext.dict.yaml",
--       "dicts/other_kaomoji.dict.yaml",
--       -- "dicts/rime_ice.others.dict.yaml",
--       { "dicts/yuhao_pinyin.dict.yaml",  { initial_quality = .5 } },
--     },
--     {
--       columns = { "text", "code", "weight" },
--       read_from = "...",
--       common_charset = "dicts/charsets.txt",
--       -- auto_encode = true,
--       compress = true,
--       by_weight = true,
--       algebra = {
--         -- Lua 正则的一些坑： https://www.cnblogs.com/meamin9/p/4502461.html
--         dt.erase("^xx$"),
--         dt.erase(" xx$"),
--         dt.erase("^xx "),
--         dt.erase(" xx "),
--         dt.derive("^([jqxy])u$", "%1v"),
--         dt.derive(" ([jqxy])u$", " %1v"),
--         dt.derive("^([jqxy])u ", "%1v "),
--         dt.derive(" ([jqxy])u ", " %1v "),
--         -- dt.derive("^([aoe])([ioun])$", "%1%1%2"),
--         -- dt.derive(" ([aoe])([ioun])$", " %1%1%2"),
--         -- dt.derive("^([aoe])([ioun]) ", "%1%1%2 "),
--         -- dt.derive(" ([aoe])([ioun]) ", " %1%1%2 "),
--         dt.xform("^([aoe])(ng)$", "%1%1%2"),
--         dt.xform("^([aoe])(ng) ", "%1%1%2 "),
--         dt.xform(" ([aoe])(ng)$", " %1%1%2"),
--         dt.xform(" ([aoe])(ng) ", " %1%1%2 "),
--         dt.xform("^([aoe])$", "%1%1"),
--         dt.xform("^([aoe]) ", "%1%1 "),
--         dt.xform(" ([aoe])$", " %1%1"),
--         dt.xform(" ([aoe]) ", " %1%1 "),
--         dt.xform("iu$", "Q"),
--         dt.xform("iu ", "Q "),
--         dt.xform("(%S)ei$", "%1W"),
--         dt.xform("(%S)ei ", "%1W "),
--         dt.xform("uan$", "R"),
--         dt.xform("uan ", "R "),
--         dt.xform("[uv]e$", "T"),
--         dt.xform("[uv]e ", "T "),
--         dt.xform("un$", "Y"),
--         dt.xform("un ", "Y "),
--         dt.xform("^sh", "U"),
--         dt.xform(" sh", " U"),
--         dt.xform("^ch", "I"),
--         dt.xform(" ch", " I"),
--         dt.xform("^zh", "V"),
--         dt.xform(" zh", " V"),
--         dt.xform("uo$", "O"),
--         dt.xform("uo ", "O "),
--         dt.xform("ie$", "P"),
--         dt.xform("ie ", "P "),
--         dt.xform("i?ong$", "S"),
--         dt.xform("i?ong ", "S "),
--         dt.xform("uai$", "K"),
--         dt.xform("uai ", "K "),
--         dt.xform("ing$", "K"),
--         dt.xform("ing ", "K "),
--         dt.xform("(%S)ai$", "%1D"),
--         dt.xform("(%S)ai ", "%1D "),
--         dt.xform("(%S)en$", "%1F"),
--         dt.xform("(%S)en ", "%1F "),
--         dt.xform("(%S)eng$", "%1G"),
--         dt.xform("(%S)eng ", "%1G "),
--         dt.xform("[iu]ang$", "L"),
--         dt.xform("[iu]ang ", "L "),
--         dt.xform("(%S)ang$", "%1H"),
--         dt.xform("(%S)ang ", "%1H "),
--         dt.xform("ian$", "M"),
--         dt.xform("ian ", "M "),
--         dt.xform("(%S)an$", "%1J"),
--         dt.xform("(%S)an ", "%1J "),
--         dt.xform("(%S)ou$", "%1Z"),
--         dt.xform("(%S)ou ", "%1Z "),
--         dt.xform("[iu]a$", "X"),
--         dt.xform("[iu]a ", "X "),
--         dt.xform("iao$", "N"),
--         dt.xform("iao ", "N "),
--         dt.xform("(%S)ao$", "%1C"),
--         dt.xform("(%S)ao ", "%1C "),
--         dt.xform("ui$", "V"),
--         dt.xform("ui ", "V "),
--         dt.xform("in$", "B"),
--         dt.xform("in ", "B "),
--         dt.xlit("QWRTYUIOPSDFGHJKLZXCVBNM", "qwrtyuiopsdfghjklzxcvbnm"),
--         dt.xform(" ", ""),
--       }
--     }
--   )
--   return "py-zh.bin"
-- end)

vim.uv.run()
