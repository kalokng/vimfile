-- lualine.nvim — replacement for galaxyline.nvim (see lua/plugins/galaxyline.lua.disabled).
--
-- Why the move: galaxyline is dead upstream (last commit Jan 2023) and Nvim 0.13
-- removed vim.lsp.buf_get_clients/get_active_clients, which it calls, so its
-- statusline builder threw on every redraw. Worse, it assigned the *window-local*
-- 'statusline' option for every window it entered; since Nvim 0.12 a floating
-- window draws a statusline whenever its local value is set, so entering a float
-- (fzf-lua's picker, quickfix-style popups, ...) painted a bar inside the float.
-- lualine's refresh scope skips popups (lualine.lua filters win_gettype()=='popup'),
-- so floats stay clean.
--
-- The bar below is a segment-for-segment port of the old galaxyline config: same
-- order, same Nerd Font glyphs (referenced by code point so the output is
-- byte-identical instead of depending on lualine's default symbols), same colours
-- -- those are the literal values of galaxyline's theme.default, including the
-- '#2e3464' background override. 'set termguicolors' is on (ordinary.vim:3), so
-- hex is the right currency here.
--
-- Deviations from the galaxyline bar, all forced by lualine's model:
--   * git branch lives in the centred lualine_c section (galaxyline's `mid`)
--   * the coc status segment (old mid[1]) is gone -- LSP info is optional
--   * filesize uses lualine's built-in formatter ('1.5 KB' instead of '1.5k ')
--   * the darkblue block's left arrow sits at the block's own edge, not in front
--     of the filename; the trailing fill to the right edge is navy (lualine ends
--     the line with lualine_c's highlight) instead of darkgreen
--   * Nvim 1.0 drops vim.api.nvim_buf_get_option; this file does not use it

return {
	'nvim-lualine/lualine.nvim',
	dependencies = { 'kyazdani42/nvim-web-devicons' }, -- already in lua/plugins/nvim-web-devicons.lua
	lazy = false,                                      -- galaxyline loaded at startup too; avoids a flash of Nvim's default bar
	config = function()
		local colors = {
			bg = '#2e3464', -- the old `colors.bg='#2e3464'` override
			fg = '#bbc2cf',
			yellow = '#ECBE7B',
			cyan = '#008080',
			darkblue = '#081633',
			green = '#98be65',
			orange = '#FF8800',
			violet = '#a9a1e1',
			magenta = '#c678dd',
			blue = '#51afef',
			red = '#ec5f67',
			darkred = '#804040',
			darkgreen = '#98be55',
			lightgray = '#c0c0c0',
			gray = '#808080',
		}

		local function u(cp)
			return vim.fn.nr2char(cp) -- Nerd Font glyph / powerline arrow by code point
		end

		local g = {
			err = ' ' .. u(0xf057) .. ' ',
			warn = ' ' .. u(0xf071) .. ' ',
			hint = ' ' .. u(0xf06a) .. ' ',
			info = ' ' .. u(0xf05a) .. ' ',
			branch = u(0xf418) .. ' ',
			file = u(0xf15c),
			arrow_l = u(0xe0b6),
			arrow_r = u(0xe0b4),
		}

		-- mode colours, as in the galaxyline config. '\022' is Ctrl-V (block visual)
		-- and '\019' is Ctrl-S; vim.fn.mode() returns those raw control chars.
		local mode_color = {
			n = colors.red, i = colors.green, v = colors.blue, ['\022'] = colors.blue,
			V = colors.blue, c = colors.magenta, no = colors.red, s = colors.orange,
			S = colors.orange, ['\019'] = colors.orange, ic = colors.yellow,
			R = colors.violet, Rv = colors.violet, cv = colors.red, ce = colors.red,
			r = colors.cyan, rm = colors.cyan, ['r?'] = colors.cyan, ['!'] = colors.red,
			t = colors.red,
		}
		local mode_name = { ['\022'] = '^V', ['\019'] = '^S' }

		-- ---- providers, ported from the old config ------------------------------
		-- '% 2s ' pads like galaxyline did, so mode changes don't jitter the bar.
		local function mode_str()
			local m = vim.fn.mode()
			return string.format('% 2s ', mode_name[m] or m)
		end

		local function line_column()
			local line, column, vcolumn = vim.fn.line('.'), vim.fn.col('.'), vim.fn.virtcol('.')
			if column == vcolumn then
				return string.format('%d,%d', line, column)
			end
			return string.format('%d,%d-%d', line, column, vcolumn)
		end

		local function current_line_percent()
			local first, last, total = vim.fn.line('w0'), vim.fn.line('w$'), vim.fn.line('$')
			if first == 1 then
				if last == total then return 'All ' end
				return 'Top '
			elseif last == total then
				return 'Bot '
			end
			local result = math.floor((vim.fn.line('.') / total) * 100)
			-- '%%' is one literal '%' in a statusline. A bare '% ' makes Nvim reject the
			-- whole option (E539: Illegal character), which aborts lualine's refresh
			-- and freezes the bar at its last good value.
			return result .. '%% '
		end

		-- full path in front of the filename, but only while it still fits
		local function file_dir()
			local path, name = vim.fn.expand('%:p:~'), vim.fn.expand('%:t')
			if vim.fn.winwidth(0) < vim.fn.strdisplaywidth(path) + 20 then
				return ''
			end
			return string.sub(path, 0, vim.fn.strridx(path, name))
		end

		local function different_cwd()
			if vim.bo.buftype ~= '' or vim.api.nvim_buf_get_name(0) == '' then return end
			local cwd = vim.fn.getcwd()
			if cwd ~= vim.fn.expand('%:p:h') then return cwd end
		end

		local pwd_expr = '%{v:lua.LualineWorkingDir()}'
		function _G.LualineWorkingDir()
			local cwd = different_cwd()
			if not cwd then return '' end

			-- Measure the finished bar without this expression or the %= filler.
			local rest = vim.wo.statusline:gsub(vim.pesc(pwd_expr), '')
			local used = vim.api.nvim_eval_statusline(rest, { maxwidth = 0 }).width
			local space = vim.fn.winwidth(0) - used - #' pwd:  '
			local dir = vim.fn.fnamemodify(cwd, ':~')
			if vim.fn.strdisplaywidth(dir) > space then dir = vim.fn.pathshorten(dir) end
			if vim.fn.strdisplaywidth(dir) > space then return '' end
			return ' pwd: ' .. dir .. ' '
		end

		-- byte value of the character under the cursor ('×' on an empty spot)
		local function cursor_char()
			if vim.fn.mode() == 'i' then return '' end
			local l = vim.fn.getline('.')
			local c = vim.fn.strcharpart(l, vim.fn.charidx(l, vim.fn.col('.') - 1, 1))
			if c == '' then return '×' end
			return string.format('0x%02X', vim.fn.char2nr(c))
		end

		local function special_filetype()
			local ft = vim.bo.filetype
			if ft == 'nerdtree' then return false end
			if ft == 'qf' then return false end
			return true
		end

		local function buffer_not_empty()
			return vim.fn.empty(vim.fn.expand('%:t')) ~= 1
		end

		local function wide(width)
			return function() return vim.fn.winwidth(0) >= width end
		end

		local function branch_visible()
			if vim.fn.winwidth(0) < 80 then return false end
			return vim.fn.isdirectory(vim.fn.finddir('.git', '.;')) == 1
				or vim.fn.filereadable(vim.fn.findfile('.git', '.;')) == 1
		end

		local diag = function(severity, symbol, bg)
			return {
				'diagnostics',
				sources = { 'nvim_diagnostic', 'coc' },
				sections = { severity },
				symbols = { [severity] = symbol },
				update_in_insert = false,
				color = { fg = colors.bg, bg = bg },
				diagnostics_color = { [severity] = { fg = colors.bg, bg = bg } },
			}
		end

		require('lualine').setup {
			options = {
				icons_enabled = true,
				theme = {
					-- everything sits on the navy bar; individual components override
					-- their own colour where galaxyline used a dedicated group
					normal = { a = { bg = colors.bg, fg = colors.bg, gui = 'bold' }, b = { bg = colors.bg, fg = colors.fg }, c = { bg = colors.bg, fg = colors.fg } },
					inactive = { a = { bg = colors.bg, fg = colors.fg }, b = { bg = colors.bg, fg = colors.fg }, c = { bg = colors.bg, fg = colors.fg } },
				},
				-- arrows are set per component (separator = { left/right = ... }),
				-- so no global separators -- that is how galaxyline drew its blocks
				section_separators = '',
				component_separators = '',
				globalstatus = false, -- per-window bars, as before; floats are handled below
				always_divide_middle = true,
				disabled_filetypes = {},
			},
			sections = {
				lualine_a = {
					{ mode_str, padding = 0, color = function()
						return { fg = colors.bg, bg = mode_color[vim.fn.mode()] or colors.red, gui = 'bold' }
					end },
				},
				lualine_b = {
					'filesize',
					{ 'filetype', icon_only = true, colored = true, padding = { right = 0 }, cond = buffer_not_empty },
					{ file_dir, padding = { left = 0, right = 0 }, cond = buffer_not_empty, color = { fg = colors.lightgray, bg = colors.bg, gui = 'bold' } },
					{ 'filename', padding = { left = 0 }, cond = buffer_not_empty, color = function()
						return { fg = different_cwd() and colors.orange or colors.magenta, bg = colors.bg, gui = 'bold' }
					end },
					{ current_line_percent, padding = 0, separator = { left = g.arrow_l }, color = { fg = colors.fg, bg = colors.darkblue, gui = 'bold' } },
					{ line_column, padding = 0, separator = { right = g.arrow_r }, color = { fg = colors.fg, bg = colors.darkblue } },
					diag('error', g.err, colors.red),
					diag('warn', g.warn, colors.yellow),
					diag('hint', g.hint, colors.cyan),
					diag('info', g.info, colors.blue),
				},
				lualine_c = {
					{ 'branch', icon = g.branch, cond = branch_visible, color = { fg = colors.orange, bg = colors.bg, gui = 'bold' } },
					{ function() return pwd_expr end, padding = 0, color = { fg = colors.lightgray, bg = colors.bg } },
				},
				lualine_x = {
					-- GetCacheFTimeStr/AliasEnc are the user's own VimL helpers
					-- (ordinary.vim:1210 and :1271); the mtime one caches internally
					{ 'GetCacheFTimeStr', icon = g.file, cond = function() return special_filetype() and vim.fn.winwidth(0) >= 80 end, color = { fg = colors.green, bg = colors.bg } },
				},
				lualine_y = {
					{ cursor_char, cond = special_filetype, separator = { left = g.arrow_l }, color = { fg = colors.fg, bg = colors.darkred } },
					{ 'AliasEnc', padding = { right = 0 }, cond = special_filetype, separator = { right = g.arrow_r }, color = { fg = colors.bg, bg = colors.darkgreen, gui = 'bold' } },
				},
				lualine_z = {
					{ 'fileformat', padding = { left = 1, right = 1 }, cond = special_filetype, color = { fg = colors.bg, bg = colors.darkgreen, gui = 'bold' } },
				},
			},
			-- the old gl.short_line_left / short_line_right
			inactive_sections = {
				lualine_a = {},
				lualine_b = {},
				lualine_c = {
					{ 'filetype', padding = { right = 0 }, color = { fg = colors.blue, bg = colors.bg, gui = 'bold' } },
					{ 'filesize', cond = buffer_not_empty, color = { fg = colors.fg, bg = colors.bg } },
					{ file_dir, padding = 0, cond = buffer_not_empty, color = { fg = colors.gray, bg = colors.bg } },
					{ 'filename', padding = { left = 0 }, separator = { left = g.arrow_l }, cond = buffer_not_empty, color = { fg = colors.fg, bg = colors.bg, gui = 'bold' } },
					{ current_line_percent, padding = 0, color = { fg = colors.fg, bg = colors.darkblue, gui = 'bold' } },
					{ line_column, padding = 0, color = { fg = colors.fg, bg = colors.darkblue } },
				},
				lualine_x = {
					{ function() return vim.wo.scb and 'B' or '' end, padding = 0, color = { fg = colors.fg, bg = colors.bg } },
					{ 'filetype', icon_only = true, colored = true, padding = 0, color = { fg = colors.fg, bg = colors.bg } },
				},
				lualine_y = {},
				lualine_z = {},
			},
		}

		-- No statusline in floating windows (fzf-lua's picker and friends).
		-- Nvim >= 0.12 paints a float's statusline as soon as the float's *local*
		-- 'statusline' is non-empty (runtime doc news-0.12.txt:112). lualine never
		-- writes one for a popup, so clearing it once at window creation sticks --
		-- unlike the same autocmd under galaxyline, which repainted from a timer.
		vim.api.nvim_create_autocmd('WinNew', {
			desc = 'No statusline in floating windows',
			callback = function(ev)
				local win = tonumber(ev.match)
				if not win or not vim.api.nvim_win_is_valid(win) then return end
				if vim.api.nvim_win_get_config(win).relative == '' then return end
				vim.wo[win].statusline = ''
			end,
		})
	end,
}
