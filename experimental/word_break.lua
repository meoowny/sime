-- alternative: AC 自动机，但没想到什么高效的应用
local function breakWord(input, word_dict, fuzzy)
  local len = #input
  local record = {}
  local extended = {}
  for i = len, 1, -1 do
    record[i] = {}
    -- TODO: 改用 Trie，直接用现在的反查码表
    local node = word_dict.root
    for j = i, len do
      node = word_dict:step(node, input:byte(j))
      if not node then break end
      if j == len then table.insert(extended, i) end
      local leaf = word_dict:step(node, 9 --[[('\t'):byte(1)]])
      if (fuzzy or leaf and word_dict:isLeaf(leaf)) then
        table.insert(record[i], j)
      end
    end
  end
  return record
end

-- TODO: 增量更新
local function updateWordBread(input, word_dict, fuzzy, new_char, record, extended)
  local len = #input + 1
  local new_extend = {}
  table.insert(extended, 1, len)
  for _, i in ipairs(extended) do
    record[i] = {}
    local node = word_dict.root
    for j = i, len - 1 do
      node = word_dict:step(node, input:byte(j))
      if not node then break end
    end
    node = node and word_dict:step(node, new_char:byte(1))
    if node then
      table.insert(new_extend, i)
      local leaf = word_dict:step(node, 9 --[[('\t'):byte(1)]])
      if (fuzzy or leaf and word_dict:isLeaf(leaf)) then
        table.insert(record[i], len)
      end
    end
  end
  print("to be extended: ", vim.inspect(new_extend))
  return record, new_extend
end

local SY = {
  -- "nga\t", "g\t",
  "a\t", "ai\t", "an\t", "ang\t", "ao\t", "ba\t", "bai\t", "ban\t", "bang\t", "bao\t",
  "bei\t", "ben\t", "beng\t", "bi\t", "bian\t", "biao\t", "bie\t", "bin\t", "bing\t", "bo\t",
  "bu\t", "ca\t", "cai\t", "can\t", "cang\t", "cao\t", "ce\t", "cen\t", "ceng\t", "cha\t",
  "chai\t", "chan\t", "chang\t", "chao\t", "che\t", "chen\t", "cheng\t", "chi\t", "chong\t", "chou\t",
  "chu\t", "chua\t", "chuai\t", "chuan\t", "chuang\t", "chui\t", "chun\t", "chuo\t", "ci\t", "cong\t",
  "cou\t", "cu\t", "cuan\t", "cui\t", "cun\t", "cuo\t", "da\t", "dai\t", "dan\t", "dang\t",
  "dao\t", "de\t", "dei\t", "den\t", "deng\t", "di\t", "dia\t", "dian\t", "diao\t", "die\t",
  "ding\t", "diu\t", "dong\t", "dou\t", "du\t", "duan\t", "dui\t", "dun\t", "duo\t", "e\t",
  "ei\t", "en\t", "eng\t", "er\t", "fa\t", "fan\t", "fang\t", "fei\t", "fen\t", "feng\t",
  "fiao\t", "fo\t", "fou\t", "fu\t", "ga\t", "gai\t", "gan\t", "gang\t", "gao\t", "ge\t",
  "gei\t", "gen\t", "geng\t", "gong\t", "gou\t", "gu\t", "gua\t", "guai\t", "guan\t", "guang\t",
  "gui\t", "gun\t", "guo\t", "ha\t", "hai\t", "han\t", "hang\t", "hao\t", "he\t", "hei\t",
  "hen\t", "heng\t", "hong\t", "hou\t", "hu\t", "hua\t", "huai\t", "huan\t", "huang\t", "hui\t",
  "hun\t", "huo\t", "ji\t", "jia\t", "jian\t", "jiang\t", "jiao\t", "jie\t", "jin\t", "jing\t",
  "jiong\t", "jiu\t", "ju\t", "juan\t", "jue\t", "jun\t", "ka\t", "kai\t", "kan\t", "kang\t",
  "kao\t", "ke\t", "kei\t", "ken\t", "keng\t", "kong\t", "kou\t", "ku\t", "kua\t", "kuai\t",
  "kuan\t", "kuang\t", "kui\t", "kun\t", "kuo\t", "la\t", "lai\t", "lan\t", "lang\t", "lao\t",
  "le\t", "lei\t", "leng\t", "li\t", "lia\t", "lian\t", "liang\t", "liao\t", "lie\t", "lin\t",
  "ling\t", "liu\t", "lo\t", "long\t", "lou\t", "lu\t", "luan\t", "lue\t", "lun\t", "luo\t",
  "lv\t", "ma\t", "mai\t", "man\t", "mang\t", "mao\t", "me\t", "mei\t", "men\t", "meng\t",
  "mi\t", "mian\t", "miao\t", "mie\t", "min\t", "ming\t", "miu\t", "mo\t", "mou\t", "mu\t",
  "na\t", "nai\t", "nan\t", "nang\t", "nao\t", "ne\t", "nei\t", "nen\t", "neng\t", "ni\t",
  "nian\t", "niang\t", "niao\t", "nie\t", "nin\t", "ning\t", "niu\t", "nong\t", "nou\t", "nu\t",
  "nuan\t", "nue\t", "nun\t", "nuo\t", "nv\t", "o\t", "ou\t", "pa\t", "pai\t", "pan\t",
  "pang\t", "pao\t", "pei\t", "pen\t", "peng\t", "pi\t", "pian\t", "piao\t", "pie\t", "pin\t",
  "ping\t", "po\t", "pou\t", "pu\t", "qi\t", "qia\t", "qian\t", "qiang\t", "qiao\t", "qie\t",
  "qin\t", "qing\t", "qiong\t", "qiu\t", "qu\t", "quan\t", "que\t", "qun\t", "ran\t", "rang\t",
  "rao\t", "re\t", "ren\t", "reng\t", "ri\t", "rong\t", "rou\t", "ru\t", "rua\t", "ruan\t",
  "rui\t", "run\t", "ruo\t", "sa\t", "sai\t", "san\t", "sang\t", "sao\t", "se\t", "sen\t",
  "seng\t", "sha\t", "shai\t", "shan\t", "shang\t", "shao\t", "she\t", "shei\t", "shen\t", "sheng\t",
  "shi\t", "shou\t", "shu\t", "shua\t", "shuai\t", "shuan\t", "shuang\t", "shui\t", "shun\t", "shuo\t",
  "si\t", "song\t", "sou\t", "su\t", "suan\t", "sui\t", "sun\t", "suo\t", "ta\t", "tai\t",
  "tan\t", "tang\t", "tao\t", "te\t", "tei\t", "teng\t", "ti\t", "tian\t", "tiao\t", "tie\t",
  "ting\t", "tong\t", "tou\t", "tu\t", "tuan\t", "tui\t", "tun\t", "tuo\t", "wa\t", "wai\t",
  "wan\t", "wang\t", "wei\t", "wen\t", "weng\t", "wo\t", "wu\t", "xi\t", "xia\t", "xian\t",
  "xiang\t", "xiao\t", "xie\t", "xin\t", "xing\t", "xiong\t", "xiu\t", "xu\t", "xuan\t", "xue\t",
  "xun\t", "ya\t", "yan\t", "yang\t", "yao\t", "ye\t", "yi\t", "yin\t", "ying\t", "yo\t",
  "yong\t", "you\t", "yu\t", "yuan\t", "yue\t", "yun\t", "za\t", "zai\t", "zan\t", "zang\t",
  "zao\t", "ze\t", "zei\t", "zen\t", "zeng\t", "zha\t", "zhai\t", "zhan\t", "zhang\t", "zhao\t",
  "zhe\t", "zhei\t", "zhen\t", "zheng\t", "zhi\t", "zhong\t", "zhou\t", "zhu\t", "zhua\t", "zhuai\t",
  "zhuan\t", "zhuang\t", "zhui\t", "zhun\t", "zhuo\t", "zi\t", "zong\t", "zou\t", "zu\t", "zuan\t",
  "zui\t", "zun\t", "zuo\t",
}

----------------------------------------------------------------------

local Object = {}
function Object:init() end

local function Class(static_members, parent)
  local class = static_members or {}
  class.__index = class
  local meta_class = { __index = parent or Object }
  class.mt = meta_class -- 用于优化 __call，如 Num64 处可以减少一次 init 调用
  function meta_class:__call(...)
    local obj = setmetatable({}, class)
    obj:init(...)
    return obj
  end
  return setmetatable(class, meta_class)
end

---@class NHTrieNode
---@field char integer
---@field fail integer
---@field parent integer
---@field children table<string, integer>
---@field value any
---@field is_leaf boolean
local NHTrieNode = Class()

function NHTrieNode:init(char, parent, is_leaf, value)
  self.char = char
  self.parent = parent or -1
  self.children = {}
  self.is_leaf = is_leaf or false
  self.value = value
end

---@class NHTrie
---@field private node NHTrieNode[]
---@field private root integer
---@field private free_node integer[]
---@field private max_node integer
local NHTrie = Class()

function NHTrie:init()
  self.node =  {NHTrieNode()}
  self.root = 1
  self.free_node = {}
  self.max_node = 1
end

function NHTrie:push(bytes, value)
  local state = self.root
  for _, byte in ipairs(bytes) do
    if not self.node[state].children[byte] then
      local new_state
      if self.free_node[1] then
        new_state = table.remove(self.free_node, 1)
      else
        self.max_node = self.max_node + 1
        new_state = self.max_node
      end
      self.node[new_state] = NHTrieNode(string.char(byte), state)
      self.node[state].children[byte] = new_state
    end
    state = self.node[state].children[byte]
  end
  self.node[state].is_leaf = true
  self.node[state].value = self.node[state].value or {}
  table.insert(self.node[state].value, value)
end

function NHTrie:check(bytes)
  local state = self.root
  for _, byte in ipairs(bytes) do
    state = self.node[state].children[byte]
    if not state then return false end
  end
  return self.node[state].is_leaf
end

function NHTrie:step(state, byte)
  return self.node[state].children[byte]
end

function NHTrie:isLeaf(state)
  return self.node[state].is_leaf
end

---@type integer[]|string[]
local chars = {'\t', 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z'}
for i = 1, #chars do
  chars[i] = chars[i]:byte(1)
end
function NHTrie:build()
  local q = {}
  self.node[self.root].fail = self.root
  for _, byte in ipairs(chars) do
    local child_state = self.node[self.root].children[byte]
    if child_state then
      self.node[child_state].fail = self.root
      table.insert(q, child_state)
    end
  end
  while q[1] do
    local state = table.remove(q, 1)
    for _, byte in ipairs(chars) do
      local child_state = self.node[state].children[byte]
      if child_state then
        local fafail = state
        local fail
        repeat
          fafail = self.node[fafail].fail
          fail = self.node[fafail].children[byte]
        until fail ~= nil or fafail == self.root
        self.node[child_state].fail = fail or self.root
        table.insert(q, child_state)
      end
    end
  end
end

function NHTrie:getFail(state)
  return self.node[state].fail
end

function NHTrie:getPath(state)
  local result = {}
  while self.node[state].parent ~= -1 do
    table.insert(result, 1, self.node[state].char)
    state = self.node[state].parent
  end
  return table.concat(result)
end

function NHTrie:testPrint(state, prompt)
  if self:step(state, 9) then
    print(prompt, self:getPath(state))
  end
end

----------------------------------------------------------------------

local function wordBreak(input, fuzzy)
  local trie = NHTrie()
  for _, syllable in ipairs(SY) do
    trie:push({syllable:byte(1, -1)})
  end
  -- AC
  trie:build()
  local state = trie.root
  for _, byte in ipairs {("chengashi"):byte(1, -1)} do
    local new_state = trie:step(state, byte)
    if new_state then
      state = new_state
    else
      local confirm = false
      new_state = state
      repeat
        new_state = trie:getFail(new_state)
        trie:testPrint(new_state, "====")
        if not confirm and trie:step(new_state, byte) then
          confirm = true
          state = new_state
        end
      until new_state == 1
      state = trie:step(state, byte)
    end
    trie:testPrint(state, "test")
  end

  updateWordBread(input, trie, fuzzy, 'c', {}, {})
  return breakWord(input, trie, fuzzy)
end

local function bw2(str)
  local breaks = wordBreak(str, false)
  local stack = { { anchor = 1, index = 1 } }
  local result = {}
  print(vim.inspect(breaks))
  local wrapped_bw_incur = coroutine.wrap(function()
    while #stack > 0 do
      local top = stack[#stack]

      if top.anchor == stack.last_anchor then
        table.remove(result)
      end
      local break_len = #breaks[top.anchor]
      if top.index > break_len then
        table.remove(stack)
        stack.last_anchor = stack[#stack] and stack[#stack].anchor
      else
        local tail = breaks[top.anchor][break_len - top.index + 1]
        stack.last_anchor = top.anchor
        table.insert(result, str:sub(top.anchor, tail))

        top.index = top.index + 1
        if tail < #str then
          table.insert(stack, { anchor = tail + 1, index = 1 })
        elseif tail == #str then
          coroutine.yield(result)
        end
      end
    end
  end)
  return wrapped_bw_incur
end

----------------------------------------------------------------------

local LoopIter = {}

function LoopIter.new(iter)
  local tbl = {
    iter = iter,
    is_consumed = false,
    buffer = {},
    current_index = 0,
  }
  return setmetatable(tbl, {
    __index = LoopIter,
    __call = LoopIter.next,
  })
end

function LoopIter:next()
  ::consumed::
  if self.is_consumed then
    self.current_index = self.current_index % #self.buffer + 1
    return self.buffer[self.current_index]
  else
    local result = self.iter()
    if result == nil then
      self.is_consumed = true
      goto consumed
    end
    result = table.concat(result, ',')
    self.current_index = self.current_index + 1
    table.insert(self.buffer, result)
    return result
  end
end

----------------------------------------------------------------------

local function manBreak(str)
  -- TODO: manual split words
  local slice = vim.split(str, "'")
  return bw2(slice[1])
end

local input = "gexindeceshiduizhegexindeshurufaeryandequanceshihaishikeyidezhegesuduguandianshihaode"

for k in manBreak(input) do
  print(table.concat(k, ','))
end

local i = 0
for k in LoopIter.new(manBreak("ceshi")) do
  print(k)
  i = i + 1
  if i > 5 then break end
end
