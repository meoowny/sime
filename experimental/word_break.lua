---@param input string
---@param word_dict Datrie
---@return integer[][]
local function breakWord(input, word_dict)
  local dp = { true }
  local record = {}
  for i = 1, #input do
    record[i] = {}
    for j = 1, i do
      local piece = input:sub(j, i)
      if dp[j] and word_dict[piece] then
        dp[i + 1] = true
        table.insert(record[i], j)
      end
    end
  end
  return record
end

-- alternative: AC 自动机，但没想到什么高效的应用
local function breakWord2(input, word_dict, fuzzy)
  local len = #input
  -- dp 可有可无，主要是剪枝用
  -- local dp = {}
  -- dp[len] = true
  local record = {}
  for i = len, 1, -1 do
    record[i] = {}
    -- TODO: 改用 Trie，直接用现在的反查码表
    local node = word_dict.root
    for j = i, len do
      node = word_dict:step(node, input:byte(j))
      if not node then break end
      local leaf = word_dict:step(node, 9 --[[('\t'):byte(1)]])
      if --[[dp[j] and]] (fuzzy or leaf and word_dict:isLeaf(leaf)) then
        -- dp[i - 1] = true
        table.insert(record[i], j)
      end
    end
  end
  return record
end

-- 三种零声母方案：
-- 1 单一零声母方案（固定零声母方案）：固定一个字母做零声母，加上韵母所在键
-- 2 三分零声母方案（非固定零声母方案）：韵母首字母，加上韵母所在键
-- 3 双字母音节保留全拼，其余与 2 相同，如此处的小鹤
_G.XIAOHE = {
  q = {'q', 'iu'}, w = {'w', 'ei'}, e = {'e'}, r = {'r', 'uan', 'van'}, t = {'t', 'ue', 've'}, y = {'y', 'un'}, u = {'sh', 'u'}, i = {'ch', 'i'}, o = {'o', 'uo'}, p = {'p', 'ie'},
  a = {'a'}, s = {'s', 'ong', 'iong'}, d = {'d', 'ai'}, f = {'f', 'en'}, g = {'g', 'eng'}, h = {'h', 'ang'}, j = {'j', 'an'}, k = {'k', 'uai', 'ing'}, l = {'l', 'iang', 'uang'},
  z = {'z', 'ou'}, x = {'x', 'ua', 'ia'}, c = {'c', 'ao'}, v = {'zh', 'v', 'ui'}, b = {'b', 'in'}, n = {'n', 'iao'}, m = {'m', 'ian'},
}

local SYLLABLES = {
  a = true, ai = true, an = true, ang = true, ao = true, ba = true, bai = true, ban = true, bang = true, bao = true, bei = true, ben = true, beng = true, bi = true,
  bian = true, biao = true, bie = true, bin = true, bing = true, bo = true, bu = true, ca = true, cai = true, can = true, cang = true, cao = true, ce = true,
  cen = true, ceng = true, cha = true, chai = true, chan = true, chang = true, chao = true, che = true, chen = true, cheng = true, chi = true, chong = true,
  chou = true, chu = true, chua = true, chuai = true, chuan = true, chuang = true, chui = true, chun = true, chuo = true, ci = true, cong = true, cou = true,
  cu = true, cuan = true, cui = true, cun = true, cuo = true, da = true, dai = true, dan = true, dang = true, dao = true, de = true, dei = true, den = true,
  deng = true, di = true, dia = true, dian = true, diao = true, die = true, ding = true, diu = true, dong = true, dou = true, du = true, duan = true, dui = true,
  dun = true, duo = true, e = true, ei = true, en = true, eng = true, er = true, fa = true, fan = true, fang = true, fei = true, fen = true, feng = true, fiao = true,
  fo = true, fou = true, fu = true, ga = true, gai = true, gan = true, gang = true, gao = true, ge = true, gei = true, gen = true, geng = true, gong = true,
  gou = true, gu = true, gua = true, guai = true, guan = true, guang = true, gui = true, gun = true, guo = true, ha = true, hai = true, han = true, hang = true,
  hao = true, he = true, hei = true, hen = true, heng = true, hong = true, hou = true, hu = true, hua = true, huai = true, huan = true, huang = true, hui = true,
  hun = true, huo = true, ji = true, jia = true, jian = true, jiang = true, jiao = true, jie = true, jin = true, jing = true, jiong = true, jiu = true, ju = true,
  juan = true, jue = true, jun = true, ka = true, kai = true, kan = true, kang = true, kao = true, ke = true, kei = true, ken = true, keng = true, kong = true,
  kou = true, ku = true, kua = true, kuai = true, kuan = true, kuang = true, kui = true, kun = true, kuo = true, la = true, lai = true, lan = true, lang = true,
  lao = true, le = true, lei = true, leng = true, li = true, lia = true, lian = true, liang = true, liao = true, lie = true, lin = true, ling = true, liu = true,
  lo = true, long = true, lou = true, lu = true, luan = true, lue = true, lun = true, luo = true, lv = true, ma = true, mai = true, man = true, mang = true,
  mao = true, me = true, mei = true, men = true, meng = true, mi = true, mian = true, miao = true, mie = true, min = true, ming = true, miu = true, mo = true,
  mou = true, mu = true, na = true, nai = true, nan = true, nang = true, nao = true, ne = true, nei = true, nen = true, neng = true, ni = true, nian = true,
  niang = true, niao = true, nie = true, nin = true, ning = true, niu = true, nong = true, nou = true, nu = true, nuan = true, nue = true, nun = true, nuo = true,
  nv = true, o = true, ou = true, pa = true, pai = true, pan = true, pang = true, pao = true, pei = true, pen = true, peng = true, pi = true, pian = true, piao = true,
  pie = true, pin = true, ping = true, po = true, pou = true, pu = true, qi = true, qia = true, qian = true, qiang = true, qiao = true, qie = true, qin = true,
  qing = true, qiong = true, qiu = true, qu = true, quan = true, que = true, qun = true, ran = true, rang = true, rao = true, re = true, ren = true, reng = true,
  ri = true, rong = true, rou = true, ru = true, rua = true, ruan = true, rui = true, run = true, ruo = true, sa = true, sai = true, san = true, sang = true,
  sao = true, se = true, sen = true, seng = true, sha = true, shai = true, shan = true, shang = true, shao = true, she = true, shei = true, shen = true,
  sheng = true, shi = true, shou = true, shu = true, shua = true, shuai = true, shuan = true, shuang = true, shui = true, shun = true, shuo = true,
  si = true, song = true, sou = true, su = true, suan = true, sui = true, sun = true, suo = true, ta = true, tai = true, tan = true, tang = true, tao = true,
  te = true, tei = true, teng = true, ti = true, tian = true, tiao = true, tie = true, ting = true, tong = true, tou = true, tu = true, tuan = true, tui = true,
  tun = true, tuo = true, wa = true, wai = true, wan = true, wang = true, wei = true, wen = true, weng = true, wo = true, wu = true, xi = true, xia = true,
  xian = true, xiang = true, xiao = true, xie = true, xin = true, xing = true, xiong = true, xiu = true, xu = true, xuan = true, xue = true, xun = true,
  ya = true, yan = true, yang = true, yao = true, ye = true, yi = true, yin = true, ying = true, yo = true, yong = true, you = true, yu = true, yuan = true,
  yue = true, yun = true, za = true, zai = true, zan = true, zang = true, zao = true, ze = true, zei = true, zen = true, zeng = true, zha = true, zhai = true,
  zhan = true, zhang = true, zhao = true, zhe = true, zhei = true, zhen = true, zheng = true, zhi = true, zhong = true, zhou = true, zhu = true, zhua = true,
  zhuai = true, zhuan = true, zhuang = true, zhui = true, zhun = true, zhuo = true, zi = true, zong = true, zou = true, zu = true, zuan = true, zui = true,
  zun = true, zuo = true,

}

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

return function(input, fuzzy, use_trie)
  local syllables = {}
  for syllable in pairs(SYLLABLES) do
    for i = 1, #syllable do
      syllables[syllable:sub(1, i)] = true
    end
  end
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

  if use_trie then
    return breakWord2(input, trie, fuzzy)
  else
    return breakWord(input, fuzzy and syllables or SYLLABLES)
  end
end
