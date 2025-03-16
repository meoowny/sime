local nnoremap = function(lhs, rhs, desc) vim.keymap.set("n", lhs, rhs, { desc = desc }) end
local vnoremap = function(lhs, rhs, desc) vim.keymap.set("v", lhs, rhs, { desc = desc }) end
local cnoremap = function(lhs, rhs, desc) vim.keymap.set("c", lhs, rhs, { desc = desc }) end

vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

nnoremap("<C-s>", require("sime").toggle)

nnoremap('co', '<CMD>%y+<CR>')
vnoremap('cy', '"+y')
nnoremap('cy', '"+y')
nnoremap('cp', '"+p')
nnoremap('gz', 'zfi{')
nnoremap('<C-SPACE>', '@a')
nnoremap('：', ':')
nnoremap('<A-j>', '<C-w>j')
nnoremap('<A-k>', '<C-w>k')
nnoremap('<A-h>', '<C-w>h')
nnoremap('<A-l>', '<C-w>l')
cnoremap('<C-a>', '<Home>')
cnoremap('<C-f>', '<Right>')
cnoremap('<C-b>', '<Left>')

nnoremap('<LEADER>m', '<CMD>50vs ./%<.md<CR>')
nnoremap('<LEADER><TAB>', '<CMD>cn<CR>')
nnoremap('<LEADER><S-TAB>', '<CMD>cp<CR>')

nnoremap('<F11>', '<CMD>below 15sp term://bash<CR>a')
