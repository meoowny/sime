local Dict = require("nime.dict.init")
local KeyCode = require("nime.utils.misc").KeyCode
local _cand = require("nime.engine.candidate")
local NewCandidate = _cand.NewCandidate
local EmptyCandidate = _cand.EmptyCandidate

--- Base State -------------------------------------------------- {{{2

---@class State
---@field private db Dict?
local State = { get_processor = function(_, _) return nil end }
State.__index = State

function State:process(ctx, input)
  local func = self:get_processor(input) or {}
  local f = func[1] and self[func[1]] or self.normalProcess
  return f(self, ctx, func.params or input)
end

---@class EmptyState: State
local EmptyState = setmetatable({}, State)
---@class ChineseState: State
---@field private db Dict
---@field private max_code_len integer
local ChineseState = setmetatable({}, State)
---@class MacroState: State
---@field private macros table<string, Macro[]>
local MacroState = setmetatable({}, State)
---@class NumberState: State
local NumberState = setmetatable({}, State)
---@class EnglishState: State
---@field private db Dict
local EnglishState = setmetatable({}, State)

-- For output the original input chars
function State:normalProcess(ctx, _)
  ctx.menu.output = nil
  ctx.menu.confirm = true
  ctx.menu:reset()
  if self.db then self.db:reset() end
  return self
end

function State:clear(ctx, _)
  ctx.menu.confirm = true
  ctx.menu:reset()
  if self.db then self.db:reset() end
  return EmptyState
end

--- Empty State ------------------------------------------------- {{{2

function EmptyState:get_processor(input)
  if input >= '0' and input <= '9' then return { 'number' }
  elseif input >= 'a' and input <= 'z' then return { 'letter' }
  elseif input >= 'A' and input <= 'Z' then return { 'english' }
  elseif input == '/' then return { 'toMacro' }
  elseif input >= '!' and input <= '~' then return { 'punct' }
  end
end

function EmptyState:letter(ctx, input)
  return ChineseState:letter(ctx, input)
end

function EmptyState:number(ctx, input)
  return NumberState:number(ctx, input)
end

function EmptyState:english(ctx, input)
  return EnglishState:letter(ctx, input)
end

function EmptyState:punct(ctx, input)
  local punct, menu = ctx.punct, ctx.menu
  menu.confirm = true

  if type(punct[input]) == 'table' then
    local state = ctx.punc_state[input] or 1
    ctx.punc_state[input] = state % #punct[input] + 1
    menu.output = menu.output .. punct[input][state]
  else
    menu.output = menu.output .. punct[input]
  end
  return EmptyState
end

function EmptyState:toMacro(ctx, input)
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  return MacroState
end

--- Chinese State ----------------------------------------------- {{{2

function ChineseState:init(schema)
  local db = Dict.new(schema.db_mode, schema.db_path)
  self.db = db
  self.max_code_len = 4
end

function ChineseState:get_processor(input)
  if input >= '0' and input <= '9' then return { 'select', params = { id = input - '0' } }
  elseif input == ' ' then return { 'select' }
  elseif input == ';' then return { 'select', params = { id = 2 } }
  elseif input == '\'' then return { 'select', params = { id = 3 } }
  elseif input == KeyCode.Tab then return { 'select', params = { id = 4 } }
  elseif input == '[' then return { 'page', params = { is_up = false } }
  elseif input == ']' then return { 'page', params = { is_up = true } }
  elseif input == KeyCode.Cr then return { 'enter' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input >= 'a' and input <= 'z' then return { 'letter' }
  elseif input >= 'A' and input <= 'Z' then return { 'caps' }
  elseif input >= '!' and input <= '~' then return { 'punct' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  end
end

function ChineseState:letter(ctx, input)
  local menu = ctx.menu
  if self.max_code_len > 0 and #menu.input >= self.max_code_len then
    self:select(ctx, input)
  end

  local is_new_input = menu.input == ''
  menu.page_offset = 0
  menu.selected_candidate = 1
  menu.input = menu.input .. input

  menu.is_composing = true
  if is_new_input then
    self.db:renewCandidate(ctx)
  else
    self.db:refineCandidate(ctx, input:byte(1))
  end
  return ChineseState
end

function ChineseState:caps(ctx, input)
  self:select(ctx, input)
  ctx.menu.output = ctx.menu.output .. (ctx.switches.use_space and ' ' or '')
  return EmptyState:english(ctx, input)
end

function ChineseState:punct(ctx, input)
  self:select(ctx, input)
  return EmptyState:punct(ctx, input)
end

function ChineseState:select(ctx, input)
  local selected_cand = ctx.menu:getCandidate(input and input.id)
  -- 无可选项时使键失效
  if selected_cand == nil then
    if not ctx.switches.ignore_mismatch then return ChineseState
    else selected_cand = EmptyCandidate
    end
  end
  ctx.menu.output = ctx.menu.output .. selected_cand.text
  return self:clear(ctx, input)
end

function ChineseState:backspace(ctx, input)
  if ctx.menu:backspace() then
    ctx.menu.page_offset = 0
    self.db:renewCandidate(ctx)
    return ChineseState
  else return self:clear(ctx, input)
  end
end

function ChineseState:enter(ctx, input)
  ctx.menu.output = ctx.menu.input
  return self:clear(ctx, input)
end

function ChineseState:page(ctx, input)
  ctx.menu:page(self.db, ctx, not input or input.is_up)
  return ChineseState
end

function ChineseState:navigate(ctx, input)
  ctx.menu:navigate(self.db, ctx, input and input.is_forward)
  return ChineseState
end

--- Macro State ------------------------------------------------- {{{2

function MacroState:init(macros_set)
  -- TODO: 添加 substate 用于处理宏中的中文输入
  self.macros = {}
  for cmd, macros in pairs(macros_set) do
    self.macros[cmd] = macros
  end
end

function MacroState:get_processor(input)
  if input == '/' then return { 'slash' }
  elseif input == ' ' then return { 'confirm' }
    -- TODO: 合适吗？这样就无法在宏中输入数字
    -- 参考当前使用的宏的配置，添加配置项，要么全做普通字符处理，
    -- 要么当有匹配宏可使用时选择匹配宏
  elseif self.command and not self.command.hijack and input >= '1' and input <= '9' then return { 'confirm', params = { id = input - '0' } }
  elseif input == KeyCode.Cr then return { 'toEmpty' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input >= '!' and input <= '~' then return { 'letter' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  end
end

local function parseMacroCommand(input)
  local iter = input:gmatch("[^/]+")
  local cmd = iter()
  local args = {}
  while true do
    local arg = iter()
    if not arg then break end
    table.insert(args, arg)
  end
  return cmd, args
end

function MacroState:slash(ctx, input)
  if ctx.menu.input == '/' or self.command and not self.command.hijack then
    return self:punct(ctx, input)
  else return self:letter(ctx, input)
  end
end

function MacroState:letter(ctx, input)
  ctx.menu.display = {}
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  local cmd, args = parseMacroCommand(ctx.menu.input:sub(2))
  -- TODO: 抽象出一个新的 loadCandidate 函数，该模式下回删后无法刷新
  -- 如果可以的话可以再抽象出一个通用的迭代器，与原 loadCandidate 函数适配
  -- 还有一个通用的 dict 类，并将原 macros 字段替换为该类型
  -- 但原 loadCandidate 函数还是需要调整，与现有的 dict 耦合过深
  local macros = self.macros[cmd]
  if type(macros) == "table" and macros then
    local hijack = false
    for i, macro in ipairs(macros) do
      ctx.menu.display[i] = macro:display(ctx, args)
      if macro.hijack then
        hijack = true
      end
    end
    self.command = { macros = macros, args = args, hijack = hijack }
  end
  return MacroState
end

function MacroState:confirm(ctx, input)
  ctx.menu.output = ''
  local id = input and input.id or ctx.menu.selected_candidate
  if self.command then
    if self.command.macros[id]:trigger(ctx, self.command.args) then
      return self:clear(ctx, input)
    else
      ctx.menu.display[id] = self.command.macros[id]:display(ctx, self.command.args)
    end
  end
  return MacroState
end

function MacroState:punct(ctx, input)
  self:toEmpty(ctx, input)
  return EmptyState:punct(ctx, input)
end

function MacroState:toEmpty(ctx, input)
  ctx.menu.output = ctx.menu.input:sub(2):gsub('/', ' ')
  return self:clear(ctx, input)
end

function MacroState:backspace(ctx, input)
  ctx.menu.display = {}
  if ctx.menu:backspace() then
    -- TODO: 重复代码，待优化重构
    local cmd, args = parseMacroCommand(ctx.menu.input:sub(2))
    local macros = self.macros[cmd]
    if type(macros) == "table" and macros then
      local hijack = false
      for i, macro in ipairs(macros) do
        ctx.menu.display[i] = macro:display(ctx, args)
        if macro.hijack then
          hijack = true
        end
      end
      self.command = { macros = macros, args = args, hijack = hijack }
    end
    return MacroState
  else return self:clear(ctx, input)
  end
end

function MacroState:navigate(ctx, input)
  -- TODO: 待优化简化
  local menu = ctx.menu
  local is_forward = input and input.is_forward or false
  local display_len = #ctx.menu.display
  if is_forward and menu.selected_candidate < display_len then
    menu.selected_candidate = menu.selected_candidate + 1
  elseif not is_forward and menu.selected_candidate > 1 then
    if menu.selected_candidate <= display_len then
      menu.selected_candidate = menu.selected_candidate - 1
    elseif display_len > 1 then
      menu.selected_candidate = display_len - 1
    elseif display_len == 1 then
      menu.selected_candidate = 1
    end
  end
  return MacroState
end

--- Number State ------------------------------------------------ {{{2

function NumberState:get_processor(input)
  if input >= '0' and input <= '9' or input == '.' or input == ':' then return { 'number' }
  elseif input == KeyCode.Cr or input == ' ' then return { 'confirm' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  end
end

function NumberState:number(ctx, input)
  ctx.menu.input = ctx.menu.input .. input
  ctx.menu.is_composing = true
  return NumberState
end

function NumberState:confirm(ctx, input)
  ctx.menu.output = ctx.menu.input
  return self:clear(ctx, input)
end

function NumberState:backspace(ctx, input)
  if ctx.menu:backspace() then return NumberState
  else return self:clear(ctx, input)
  end
end

function NumberState:normalProcess(ctx, input)
  self:confirm(ctx, input)
  return EmptyState:process(ctx, input)
end

--- English State ----------------------------------------------- {{{2

function EnglishState:init(schema)
  local db = Dict.new(schema.db_mode, schema.db_path)
  self.db = db
end

function EnglishState:get_processor(input)
  if input >= '0' and input <= '9' or input >= 'a' and input <= 'z'
    or input >= 'A' and input <= 'Z' or input == '\'' or input == '-'
    or input == '/' or input == '.' or input == '_' then return { 'letter' }
  elseif input == ' ' then return { 'confirm' }
  elseif input == ';' then return { 'confirm', params = { id = 2 } }
  elseif input == KeyCode.Cr then return { 'enter' }
  elseif input == KeyCode.Esc then return { 'clear' }
  elseif input == KeyCode.Delete then return { 'backspace' }
  elseif input == KeyCode.Up then return { 'navigate', params = { is_forward = false } }
  elseif input == KeyCode.Down then return { 'navigate', params = { is_forward = true } }
  elseif input == '[' then return { 'page', params = { is_up = false } }
  elseif input == ']' then return { 'page', params = { is_up = true } }
  end
end

function EnglishState:letter(ctx, input)
  local menu = ctx.menu
  local is_new_input = menu.input == ''
  menu.input = menu.input .. input
  menu.is_composing = true
  menu.selected_candidate = 1
  menu.page_offset = 0
  if is_new_input then
    self.db:renewCandidate(ctx, menu.input:lower())
  else
    self.db:refineCandidate(ctx, input:lower():byte(1))
  end
  return EnglishState
end

function EnglishState:select(ctx, input)
  local selected_cand = ctx.menu:getCandidate(input and input.id)
  if selected_cand == nil then
    if not ctx.switches.ignore_mismatch then selected_cand = NewCandidate(ctx.menu.input)
    else selected_cand = EmptyCandidate
    end
  end
  ctx.menu.output = ctx.menu.output .. selected_cand.text
  return self:clear(ctx, input)
end

function EnglishState:confirm(ctx, input)
  self:select(ctx, input)
  ctx.menu.output = ctx.menu.output .. (ctx.switches.use_space and ' ' or '')
  return EmptyState
end

function EnglishState:enter(ctx, input)
  ctx.menu.output = ctx.menu.input
  return self:clear(ctx, input)
end

function EnglishState:backspace(ctx, input)
  if ctx.menu:backspace() then
    self.db:renewCandidate(ctx, ctx.menu.input:lower())
    return EnglishState
  else return self:clear(ctx, input)
  end
end

function EnglishState:normalProcess(ctx, input)
  self:select(ctx, input)
  return EmptyState:process(ctx, input)
end

function EnglishState:navigate(ctx, input)
  ctx.menu:navigate(self.db, ctx, input and input.is_forward)
  return EnglishState
end

function EnglishState:page(ctx, input)
  ctx.menu:page(self.db, ctx, not input or input.is_up)
  return EnglishState
end

return {
  EmptyState = EmptyState,
  ChineseState = ChineseState,
  MacroState = MacroState,
  NumberState = NumberState,
  EnglishState = EnglishState,
}
