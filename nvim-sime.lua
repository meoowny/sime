local Sime = require "sime"
local KeyCode = Sime.KeyCode
local DictTools = Sime.DictTools
local Engine = Sime.Engine
local Macro = Sime.Macro
local SwitchMacro = Macro.SwitchMacro
local EvalMacro = Macro.EvalMacro

local M = { buf_id = 0, win_id = 0, buildDict = DictTools.buildWith, newWord = Engine.newWord }
local config = {
  page_size = 5,
  zh = {
    db_path = vim.fn.stdpath('config') .. '/db/zh.bin',
    db_mode = 'r',
    max_code_len = 4,
  },
  en = {
    db_path = vim.fn.stdpath('config') .. '/db/en.bin',
    db_mode = 'r',
  },
  switches = {
    ignore_mismatch = true,
    use_space = true,
  },
  im_name = "sime", punct = {},
  macros = {
    set = {
      SwitchMacro.new("ascii_punct"),
      SwitchMacro.new("use_space"),
      SwitchMacro.new("ignore_mismatch"),
    },
    a = {
      EvalMacro.new(function(args)
        return table.concat(args, ' ')
      end, true),
    },
    date = {
      EvalMacro.new(function()
        return os.date("%Y-%m-%d")
      end),
      EvalMacro.new(function()
        return os.date("%Y年%m月%d日")
      end),
    },
    time = {
      EvalMacro.new(function()
        return os.date("%H:%M:%S")
      end),
      EvalMacro.new(function()
        return os.date("%Y%m%d%H%M")
      end),
      EvalMacro.new(function()
        return tostring(os.time())
      end),
    },
  },
  style = {
    show_candidates = true,
    preedit_type = nil,
    preedit_style = "inline",
    show_preedit_info = true,
  },
}
local buf_config = { -- set height and width below
  style = "minimal",
  border = "rounded",
  zindex = 1100,
}

local function isInNormalOrCommand()
  local mode = vim.fn.mode()
  return mode == "c" or mode == "n"
end

local function get_cmdline_pos()
  local cmdline = vim.fn.getcmdline()
  local columns = vim.api.nvim_get_option_value("columns", {scope = "global"})
  local cmdline_width = vim.fn.strdisplaywidth(cmdline) + 1
  return math.ceil(cmdline_width / columns), cmdline_width % columns
end

local function set_candidates_win(menu)
  if menu.is_composing then
    buf_config.width = #menu.input
    local selected_candidate = menu.selected_candidate > #menu.display and #menu.display or menu.selected_candidate
    local lines = vim.iter(menu.display):enumerate():map(function (i, v)
      local text = (selected_candidate == i and "%d. [%s]" or "%d. %s"):format(i, v.text)
      local comment = v.comment and (" <%s>"):format(v.comment) or ""
      local cand = text .. comment
      buf_config.width = math.max(buf_config.width, vim.fn.strdisplaywidth(cand) + 1)
      return cand
    end):totable()

    local need_to_redraw = isInNormalOrCommand()
    if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
      M.buf_id = vim.api.nvim_create_buf(false, true)
    end
    vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
    buf_config.title = menu.input
    buf_config.height = math.max(#lines, 1)
    if need_to_redraw then
      buf_config.relative = "editor"
      buf_config.row, buf_config.col = get_cmdline_pos()
      buf_config.row = vim.api.nvim_get_option_value("lines", {scope = "global"}) - buf_config.row - (buf_config.height + 2) - 1
    else
      buf_config.relative = "cursor"
      buf_config.row = 1
      buf_config.col = 0
    end
    if selected_candidate > 0 then
      vim.api.nvim_buf_add_highlight(M.buf_id, -1, "SimeSelected", selected_candidate - 1, 3, -1)
    end
    -- vim.highlight.range(M.buf_id, 1, "SimeSelected", {selected_candidate - 1, 3}, {selected_candidate - 1, buf_config.width + 3}, {}) -- 1 的 ns_id 不合适
    if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
      M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
    else
      vim.api.nvim_win_set_config(M.win_id, buf_config)
    end
    if need_to_redraw then
      vim.cmd.redraw()
    end
  else
    if M.win_id ~= 0 and vim.api.nvim_win_is_valid(M.win_id) then
      vim.api.nvim_win_close(M.win_id, false)
    end
    M.win_id = 0
  end
end

local function get_virt_text(menu)
  local selected_candidate = menu.selected_candidate > #menu.display and #menu.display or menu.selected_candidate
  local cand = menu.display[selected_candidate]
  return cand and (cand.text .. (cand.comment and ("[%s]"):format(cand.comment) or ""))
end

local function get_preedit_info(menu)
  local block_icon = "■"
  local selected_candidate = menu.selected_candidate > #menu.display and #menu.display or menu.selected_candidate
  local len = #menu.display
  if len < 1 then
    return {{block_icon:rep(3), "DiagnosticVirtualTextError"}}
  elseif len == 1 then
    return {{block_icon, "DiagnosticVirtualTextOk"}}
  -- elseif len <= 4 then
  --   return {{block_icon:rep(selected_candidate - 1), "DiagnosticVirtualTextInfo"}, {block_icon, "DiagnosticVirtualTextOk"}, {block_icon:rep(len - selected_candidate), "DiagnosticVirtualTextInfo"}}
  else
    return {{block_icon:rep(selected_candidate - 1), "DiagnosticVirtualTextWarn"},
      {block_icon, "DiagnosticVirtualTextOk"},
      {block_icon:rep(len - selected_candidate), "DiagnosticVirtualTextWarn"}}
  end
end

local function set_preedit_extmark(menu, opts)
  if menu.is_composing then
    local virt_text = {}
    if opts.preedit_type == "preview" then
      virt_text = {{get_virt_text(menu) or menu.input, "Comment"}}
    elseif opts.preedit_type == "preview_all" then -- TODO:
    elseif opts.preedit_type == "both" then
      virt_text = {{menu.input, "Comment"}, {'(', "Comment"}, {get_virt_text(menu) or '', "Comment"}, {')', "Comment"}}
    elseif opts.preedit_type == "composition" then
      virt_text = {{menu.input, "Comment"}}
    else -- if preedit_style == "none" --> virt_text = {}
    end
    table.insert(virt_text, 1, {" ", "Normal"})
    if opts.show_preedit_info then
      vim.list_extend(virt_text, get_preedit_info(menu))
    end
    local pos = vim.api.nvim_win_get_cursor(0)
    local ns = vim.api.nvim_create_namespace("sime")
    M.ext_id = vim.api.nvim_buf_set_extmark(0, ns, pos[1] - 1, pos[2], {id = M.ext_id, virt_text = virt_text, virt_text_pos = opts.preedit_style})
  elseif M.ext_id then
    vim.api.nvim_buf_del_extmark(0, vim.api.nvim_create_namespace("sime"), M.ext_id)
    M.ext_id = nil
  end
  if isInNormalOrCommand() then
    vim.cmd.redraw()
  end
end

local function handler(im, input, keycode)
  local ch = keycode or input
  return function()
    im:processKey(ch)
    local menu = im:getMenu()
    vim.schedule(function()
      if config.style.show_candidates then
        set_candidates_win(menu)
      end
      if config.style.preedit_type then
        set_preedit_extmark(menu, config.style)
      end
    end)
    if menu.confirm then
      local is_termcode = not menu.output and input:match("^<")
      local output = menu.output or is_termcode and vim.api.nvim_replace_termcodes(input, true, false, true) or input
      vim.api.nvim_feedkeys(output, vim.fn.mode(), not is_termcode)
    end
  end
end

function M.status()
  return M.im and M.im:getStatus() or '><'
end

function M.toggle()
  if M.im then M.im:processKey(KeyCode.Shift) end
end

function M.setup(user_config)
  user_config = user_config or {}
  for _, event in ipairs(user_config.toggle_event and config.toggle_event or {}) do
    table.insert(user_config.toggle_event, event)
  end
  config = vim.tbl_deep_extend('force', config, user_config)
  local im = Engine.new(config)
  local convert = {
    ['<SPACE>'] = ' ',
    ['<ESC>'] = KeyCode.Esc, ['<C-u>'] = KeyCode.Esc, ['<CR>'] = KeyCode.Cr, ['<C-j>'] = KeyCode.Cr,
    ['<TAB>'] = KeyCode.Tab, ['<C-i>'] = KeyCode.Tab, ['<BS>'] = KeyCode.Delete, ['<C-H>'] = KeyCode.Delete,
    ['<C-n>'] = KeyCode.Down, ['<C-p>'] = KeyCode.Up, ['<Down>'] = KeyCode.Down, ['<Up>'] = KeyCode.Up,
    ['<C-b>'] = KeyCode.Left, ['<C-f>'] = KeyCode.Right, ['<Left>'] = KeyCode.Left, ['<Right>'] = KeyCode.Right,
  }
  if user_config.toggle_key then
    convert[user_config.toggle_key] = KeyCode.Shift
  end
  vim.b.keymap_name = config.im_name
  M.im = im

  vim.api.nvim_set_hl(0, "SimeSelected", {fg = "#66ccff"})
  for i = 33, 126 do -- keymap set: all puncs and letters
    vim.keymap.set('l', string.char(i), handler(im, string.char(i)), { expr = true })
  end
  for k, v in pairs(convert) do
    vim.keymap.set('l', k, handler(im, k, v), { expr = true })
  end
end

vim.api.nvim_create_user_command("SimeDump", function(opts)
  local timer = vim.uv.new_timer()
  assert(timer)
  DictTools.asyncBuildWith(opts.fargs[2], opts.fargs[1], nil, timer)
end, { nargs = "+", complete = "file" })

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
