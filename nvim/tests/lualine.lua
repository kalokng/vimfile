-- Run from the repo root: nvim --headless -u NONE -l nvim/tests/lualine.lua
local sections
package.loaded.lualine = { setup = function(opts) sections = opts.sections end }
dofile('nvim/lua/plugins/lualine.lua').config()
local pwd = sections.lualine_c[2][1]
local file_dir = sections.lualine_b[3][1]

assert(pwd() == '')
vim.cmd('edit nvim/init.vim')
vim.cmd('lcd nvim')
local columns = 300
vim.fn.winwidth = function() return columns end
assert(pwd() == '')
local filename_color = sections.lualine_b[4].color
assert(filename_color().fg == '#c678dd')
vim.cmd('lcd lua/plugins')
local dir = vim.fn.fnamemodify(vim.fn.getcwd(), ':~')
assert(pwd() == 'pwd: ' .. dir)
local path = file_dir()
local short = vim.fn.pathshorten(dir)
columns = vim.fn.strdisplaywidth(vim.fn.expand('%:p:~')) + 80 + vim.fn.strdisplaywidth(short)
assert(pwd() == 'pwd: ' .. short)
columns = columns - 1
assert(pwd() == '' and file_dir() == path and path ~= '')
assert(filename_color().fg == '#FF8800', 'filename stays orange even when pwd is hidden')
columns = 300
vim.cmd('edit ~/example.txt')
assert(file_dir() == '~/' or file_dir() == '~\\')
print('PASS: pwd shortens and disappears before the file directory')
