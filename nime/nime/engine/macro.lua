local NewCandidate = require("nime.engine.candidate").NewCandidate

---@class Macro
---@field name string
---@field catagory string
---@field display fun(Macro, Context, table):Candidate
---@field trigger fun(Macro, Context, table):boolean

---@class SwitchMacro: Macro
---@field switch string
local SwitchMacro = { catagory = "switch" }
SwitchMacro.__index = SwitchMacro

function SwitchMacro.new(switch)
  return setmetatable({ switch = switch }, SwitchMacro)
end

function SwitchMacro:display(ctx, _)
  if ctx.switches[self.switch] ~= nil then
    return NewCandidate(self.switch, tostring(ctx.switches[self.switch]))
  else
    return NewCandidate("")
  end
end

function SwitchMacro:trigger(ctx, _)
  -- TODO: 处理非布尔值属性
  local switch = ctx.switches[self.switch]
  if switch ~= nil and type(switch) == "boolean" then
    ctx.switches[self.switch] = not switch
  end
  return false
end

---@class EvalMacro: Macro
---@field hijack boolean
---@field expr fun(table):string
local EvalMacro = { catagory = "eval" }
EvalMacro.__index = EvalMacro

function EvalMacro.new(expr, hijack)
  return setmetatable({ expr = expr, hijack = hijack }, EvalMacro)
end

function EvalMacro:display(_, args)
  return NewCandidate(self.expr(args), self.catagory)
end

function EvalMacro:trigger(ctx, args)
  -- TODO: 当前使用方案的 eval 宏支持配置显示与结果计算分离
  -- 如果 expr 为 table 则在 display 与 trigger 阶段调用不同的函数
  ctx.menu.output = tostring(self.expr(args))
  return true
end

return {
  SwitchMacro = SwitchMacro,
  EvalMacro = EvalMacro,
}
