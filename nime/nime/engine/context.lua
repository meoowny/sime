local simeDebug = require("nime.utils.misc").simeDebug
local NewCandidate = require("nime.engine.candidate").NewCandidate
local StateModule = require("nime.engine.state")
local ChineseState = StateModule.ChineseState
local EnglishState = StateModule.EnglishState
local MacroState = StateModule.MacroState
local Menu = require("nime.engine.menu")

---@class Context
---@field punct table<string, string>
---@field punc_state table<string, integer>
---@field page_size integer
---@field switches table<string, boolean|string>
---@field menu Menu
---
---@field current_schema string: TODO: 添加 Schema 类或 Dict 类加强，并可以
---                                    通过方法获取到相关信息
---@field is_active boolean
local Context = {}

function Context.new(user_config)
  ChineseState:init(user_config.zh or {})
  EnglishState:init(user_config.en or {})
  MacroState:init(user_config.macros or {})

  local punct = {  -- punct should include as much as keys
    [' '] = ' ', ['\t'] = '\t', ['`'] = '`', ['~'] = '·',
    ['.'] = '。', [','] = '，', ['/'] = '/', [';'] = '；', ['\''] = { '‘', '’' },
    ['<'] = '《', ['>'] = '》', ['?'] = '？', [':'] = '：', ['\"'] = { '“', '”' },
    ['['] = '【', [']'] = '】', ['\\'] = '、', ['-'] = '-', ['='] = '=',
    ['{'] = '〖', ['}'] = '〗', ['|'] = '|', ['_'] = '——', ['+'] = '+',
    ['!'] = '！', ['@'] = '@', ['#'] = '#', ['$'] = '￥', ['%'] = '%',
    ['^'] = '……', ['&'] = '&', ['*'] = '*', ['('] = '（', [')'] = '）',
  }
  if user_config and user_config.punct then
    local user_punct = user_config.punct
    for k, v in pairs(punct) do
      punct[k] = user_punct[k] or v
    end
  end

  local switches = {
    use_space = true,
    ignore_mismatch = false,
  }
  if user_config and user_config.switches then
    local user_switches = user_config.switches
    for k, _ in pairs(switches) do
      if user_switches[k] ~= nil then
        switches[k] = user_switches[k]
      end
    end
  end

  return setmetatable({
    punct = punct,
    punc_state = {},

    menu = Menu.new(),
    page_size = 5,
    switches = switches,
  }, { __index = Context })
end

function Context:loadCandidate(dict)
  local candidate = dict.candidate
  self.menu.display = {}
  -- TODO: 优化去重逻辑，当前不考虑填满页
  local id_set = {}
  for i = 1, self.page_size do
    local state = candidate:next()
    if state == nil then break end
    local id = candidate.trie:getBase(state)
    local comment = "--" ---@type string?
    if id and not id_set[id] then
      id_set[id] = dict:getValue(id)
      simeDebug("load value:", id_set[id])
      -- TODO: 一个不成熟的编码提示
      comment = #candidate.bytes > 2 and string.char(unpack(candidate.bytes)):sub(1, -3) or nil
    end
    self.menu.display[i] = NewCandidate(id_set[id], comment)
  end
end

return Context
