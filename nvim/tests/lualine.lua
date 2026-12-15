-- Run from the repo root: nvim --headless -u NONE -l nvim/tests/lualine.lua
local sections
package.loaded.lualine = { setup = function(opts) sections = opts.sections end }
dofile('nvim/lua/plugins/lualine.lua').config()
local expr = sections.lualine_c[2][1]()
local function render(right, left)
	vim.wo.statusline = '%#Normal#' .. (left or 'file') .. expr .. '%=' .. right
	return vim.api.nvim_eval_statusline(vim.wo.statusline, { maxwidth = 0 }).str
end
local file_dir = sections.lualine_b[3][1]

assert(render('') == 'file')
vim.cmd('edit nvim/init.vim')
vim.cmd('lcd nvim')
local columns = 300
vim.fn.winwidth = function() return columns end
assert(render('') == 'file')
local filename_color = sections.lualine_b[4].color
assert(filename_color().fg == '#c678dd')
vim.cmd('lcd lua/plugins')
local dir = vim.fn.fnamemodify(vim.fn.getcwd(), ':~')
local path = file_dir()
local short = vim.fn.pathshorten(dir)
local left = path .. 'init.vim main '
local full = left .. ' pwd: ' .. dir .. ' U8'
columns = vim.fn.strdisplaywidth(full)
assert(render('U8', left) == full)
local compact = left .. ' pwd: ' .. short .. ' U8'
columns = vim.fn.strdisplaywidth(compact)
assert(render('U8', left) == compact)
assert(render('U8+', left) == left .. 'U8+')
assert(file_dir() == path and path ~= '')
assert(filename_color().fg == '#FF8800', 'filename stays orange even when pwd is hidden')
columns = 300
vim.cmd('edit ~/example.txt')
assert(file_dir() == '~/' or file_dir() == '~\\')
print('PASS: pwd shortens and disappears before the file directory')
