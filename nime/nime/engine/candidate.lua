---@class Candidate
---@field text string
---@field comment string

---@param text string?
---@param comment string?
---@return Candidate
local function NewCandidate(text, comment)
  return {text = text or "", comment = comment}
end
local EmptyCandidate = NewCandidate()

return {
  NewCandidate = NewCandidate,
  EmptyCandidate = EmptyCandidate,
}
