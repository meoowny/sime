local StateModule = require("nime.engine.state")
local EmptyState = StateModule.EmptyState
local Context = require("nime.engine.context")

---@class Engine
---@field private context Context
---@field private state State
local Engine = {}

---@param user_config table?
---@return Engine
function Engine.new(user_config)
  return setmetatable({
    state = EmptyState,
    context = Context.new(user_config)
  }, { __index = Engine })
end

---@param input string
function Engine:processKey(input)
  self.context.menu:resetOutput()
  self.state = self.state:process(self.context, input)
end

function Engine:getMenu()
  return self.context.menu
end

function Engine.newWord(key, value)
  local ChineseState = StateModule.ChineseState
  ChineseState.db:push(key, value)
  ChineseState.db:dump("test.bin")
end

return Engine
