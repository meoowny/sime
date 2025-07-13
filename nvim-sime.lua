local Sime = require "sime"
local KeyCode = Sime.KeyCode
local DictTools = Sime.DictTools
local Engine = Sime.Engine
local Macro = Sime.Macro
local SwitchMacro = Macro.SwitchMacro
local EvalMacro = Macro.EvalMacro
local uv = vim.uv

local M = { buf_id = 0, win_id = 0, buildDict = DictTools.buildWith, newWord = Engine.newWord, dt = DictTools }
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
  reverse_lookup = {
    db_path = vim.fn.stdpath('config') .. '/db/py.bin',
    db_mode = 'r',
    enable_sentence = false,
    preedit_format = { DictTools.xform("^z", "?") },
  },
  switches = {
    ignore_mismatch = true,
  },
  im_name = "sime", punct = {},
  macros = {
    set = {
      SwitchMacro("ascii_punct"),
      SwitchMacro("ignore_mismatch"),
    },
    a = {
      EvalMacro(function(args)
        return table.concat(args, ' ')
      end, true),
    },
    date = {
      EvalMacro(function()
        return os.date("%Y-%m-%d")
      end),
      EvalMacro(function()
        return os.date("%Y年%m月%d日")
      end),
    },
    time = {
      EvalMacro(function()
        return os.date("%H:%M:%S")
      end),
      EvalMacro(function()
        return os.date("%Y%m%d%H%M")
      end),
      EvalMacro(function()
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

local function set_candidates_win(composition)
  if composition:isComposing() then
    -- 输入状态获取与处理
    local input = composition:getInput()
    buf_config.width = #input
    local selected_candidate = composition:getSelectedCandidateId()
    local lines = vim.iter(composition.display):enumerate():map(function (i, v)
      local text = (selected_candidate == i and "%d. [%s]" or "%d. %s"):format(i, v:getText())
      local comment = v.comment and (" <%s>"):format(v.comment) or ""
      local cand = text .. comment
      buf_config.width = math.max(buf_config.width, vim.fn.strdisplaywidth(cand) + 1)
      return cand
    end):totable()

    -- 候选框缓存区创建与填充
    local need_to_redraw = isInNormalOrCommand()
    if M.buf_id == 0 or not vim.api.nvim_buf_is_valid(M.buf_id) then
      M.buf_id = vim.api.nvim_create_buf(false, true)
    end
    vim.api.nvim_buf_set_lines(M.buf_id, 0, -1, false, lines)
    -- 候选框配置调整，包括标题、高度、位置
    buf_config.title = input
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
    -- 候选框高亮处理
    if selected_candidate > 0 then
      -- vim.api.nvim_buf_add_highlight(M.buf_id, -1, "SimeSelected", selected_candidate - 1, 3, -1)
      vim.hl.range(M.buf_id, vim.api.nvim_create_namespace("sime"), "SimeSelected", {selected_candidate - 1, 3}, {selected_candidate - 1, -1})
    end
    if M.win_id == 0 or not vim.api.nvim_win_is_valid(M.win_id) then
      -- 显示候选框
      M.win_id = vim.api.nvim_open_win(M.buf_id, false, buf_config)
    else
      -- 更新候选内容
      vim.api.nvim_win_set_config(M.win_id, buf_config)
    end
    -- 屏幕重绘
    if need_to_redraw then
      vim.cmd.redraw()
    end
  else
    -- 关闭候选框
    if M.win_id ~= 0 and vim.api.nvim_win_is_valid(M.win_id) then
      vim.api.nvim_win_close(M.win_id, false)
    end
    M.win_id = 0
  end
end

local function get_virt_text(composition)
  local cand = composition:getCandidate()
  return cand and (cand:getText() .. (cand.comment and ("[%s]"):format(cand.comment) or ""))
end

local function get_preedit_info(composition)
  local block_icon = "■"
  local len = #composition.display
  if len < 1 then
    return {{block_icon:rep(3), "DiagnosticVirtualTextError"}}
  elseif len == 1 then
    return {{block_icon, "DiagnosticVirtualTextOk"}}
  else
    local selected_candidate = composition:getSelectedCandidateId()
    return {{block_icon:rep(selected_candidate - 1), "DiagnosticVirtualTextWarn"},
      {block_icon, "DiagnosticVirtualTextOk"},
      {block_icon:rep(len - selected_candidate), "DiagnosticVirtualTextWarn"}}
  end
end

local function set_preedit_extmark(composition, opts)
  if composition:isComposing() then
    local virt_text = {}
    local input = composition:getInput()
    -- 对于无编码显示的情况可以添加一个当前码长提示，用什么符号表示还没想好
    if opts.preedit_type == "preview" then
      virt_text = {{get_virt_text(composition) or input, "Comment"}}
    elseif opts.preedit_type == "preview_all" then -- TODO:
    elseif opts.preedit_type == "both" then
      virt_text = {{input, "Comment"}, {'(', "Comment"}, {get_virt_text(composition) or '', "Comment"}, {')', "Comment"}}
    elseif opts.preedit_type == "composition" then
      virt_text = {{input, "Comment"}}
    else -- if preedit_style == "none" --> virt_text = {}
    end
    table.insert(virt_text, 1, {" ", "Normal"})
    if opts.show_preedit_info then
      vim.list_extend(virt_text, get_preedit_info(composition))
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
    local composition = im:getContext()
    vim.schedule(function()
      if config.style.show_candidates then
        set_candidates_win(composition)
      end
      if config.style.preedit_type then
        set_preedit_extmark(composition, config.style)
      end
    end)
    if composition.confirm then
      local is_termcode = not composition.output and input:match("^<")
      local output = composition.output or is_termcode and vim.api.nvim_replace_termcodes(input, true, false, true) or input
      vim.api.nvim_feedkeys(output, vim.fn.mode(), not is_termcode)
    end
  end
end

function M.mode()
  return M.im and M.im:getMode() or '><'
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
  local im = Engine(config)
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
  local function new_work(func)
    local start = uv.now()
    uv.new_work(func, function(filename)
      print(("==== %s used %fs ===="):format(filename, (uv.now() - start) / 1000))
    end):queue(opts.fargs[2], opts.fargs[1])
  end

  new_work(function(filename, dicts)
    print("Building Chinese dict...")
    require("sime").DictTools.buildWith(filename, dicts, { compress = true })
    return filename
  end)
end, { nargs = "+", complete = "file" })

vim.api.nvim_create_autocmd("VimLeavePre", {
  pattern = "*",
  callback = function()
    if M.im then M.im:close() end
  end
})

return M
-- vim: set tw=75 ts=2 sw=2 et nu nuw=4 list lcs=eol\:$ fdm=marker:
