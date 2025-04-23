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

local function breakWord2(input, word_dict)
  local len = #input
  local dp = {}
  dp[len] = true
  local record = {}
  for i = len, 1, -1 do
    record[i] = {}
    -- TODO: 改用 Trie，直接用现在的反查码表
    -- local state = INITIAL_STATE
    for j = i, len do
      -- TODO: 改用 Trie
      -- state = word_dict:step(state, input:byte(j))
      -- local leaf = word_dict:step(state, '\t')
      -- if leaf and word_dict:isLeaf(leaf)
      local piece = input:sub(i, j)
      if dp[j] and word_dict[piece] then
        dp[i - 1] = true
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

return function(input, fuzzy, use_trie)
  local syllables = {}
  for syllable in pairs(SYLLABLES) do
    for i = 1, #syllable do
      syllables[syllable:sub(1, i)] = true
    end
  end
  return (use_trie and breakWord2 or breakWord)(input, fuzzy and syllables or SYLLABLES)
end
