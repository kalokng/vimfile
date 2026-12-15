return {
  "ibhagwan/fzf-lua",
  -- optional: provides file icons
  dependencies = { "nvim-tree/nvim-web-devicons" },
  get_selection_escaped = function(flags)
	-- flags:
	--  "e" \  -> \\
	--  "n" \n -> \\n  for multi-lines visual selection
	--  "N" \n removed
	--  "V" \V added   for marking plain ^, $, etc.
	local save_a = vim.fn.getreg('a')
	vim.fn.execute('normal! "ay')
	local result = vim.fn.getreg('a')
	vim.fn.setreg('a', save_a)
	local i = 0
	for c in flags:gmatch"." do
	  if c == 'e' then
		result = vim.fn.escape(result, '\\')
	  elseif c == 'n' then
		result = vim.fn.substitute(result, '\\n', '\\\\n', 'g')
	  elseif c == 'N' then
		result = vim.fn.substitute(result, '\\n', '', 'g')
	  elseif c == 'V' then
		result = "\\V" .. result
	  end
	end
	return result
  end,
  config = function()
	local fzf = require('fzf-lua')
	local actions = require('fzf-lua.actions')

	local function get_git_root(cwd)
	  if vim.fn.executable('git') == 0 then return '' end
	  local out = vim.system({ 'git', '-C', cwd or '.', 'rev-parse', '--show-toplevel' }, { text = true }):wait()
	  return out.code == 0 and vim.split(out.stdout, '\n')[1] or ''
	end

	local function git_root_or_cwd(cwd)
	  local root = get_git_root(cwd)
	  return root ~= '' and root or cwd
	end

	local function file_directory(opts)
	  local ctx = opts.__CTX
	  if ctx.bname ~= "" then return vim.fn.fnamemodify(ctx.bname, ":p:h") end
	  local tabnr, winnr = unpack(vim.fn.win_id2tabwin(ctx.winid))
	  return vim.fn.getcwd(winnr, tabnr)
	end

	local function change_directory(opts, cwd, last_query)
	  last_query = last_query or fzf.get_last_query()

	  local provider_name = opts.__resume_key or "files"
	  local is_grep_provider = provider_name:match("grep") ~= nil

	  local new_opts = {
		cwd = cwd,
	  }

	  if is_grep_provider then
		local call_opts = opts.__call_opts or {}
		local search = call_opts.search or opts.search or ""
		new_opts.search = search
		new_opts.no_esc = call_opts.no_esc or opts.no_esc

		-- Prefer current prompt text, then fall back to fzf's tracked last query.
		local fuzzy_query = opts.last_query or last_query

		-- Resume edge-case parity: only set `query` when non-empty.
		-- Empty query must be omitted so grep keeps `search` as its prompt value.
		if type(fuzzy_query) == "string" and #fuzzy_query > 0 and fuzzy_query ~= search then
		  new_opts.query = fuzzy_query
		end
	  else
		new_opts = vim.deepcopy(opts.__call_opts or {})
		new_opts.cwd = cwd
		new_opts.query = last_query
	  end

	  if fzf[provider_name] then
		fzf[provider_name](new_opts)
	  else
		-- Extreme fallback
		fzf.files({ cwd = cwd, query = last_query })
	  end
	end

	local function climb_up(_, opts)
	  change_directory(opts, vim.fn.fnamemodify(opts.cwd or vim.uv.cwd(), ":h"))
	end

	local function go_to_file_directory(_, opts)
	  change_directory(opts, file_directory(opts))
	end

	local function go_to_git_root(_, opts)
	  change_directory(opts, git_root_or_cwd(opts.cwd or vim.uv.cwd()))
	end

	local function pick_directory(opts, on_select)
	  local cwd = vim.fn.fnamemodify(opts.cwd or vim.uv.cwd(), ":p")
	  local cmd = { "fd", "--type", "d", "--color", "never", "--print0", "--strip-cwd-prefix" }
	  for flag, enabled in pairs({ ["--hidden"] = opts.hidden, ["--no-ignore"] = opts.no_ignore, ["--follow"] = opts.follow }) do
		if enabled then table.insert(cmd, flag) end
	  end
	  if vim.fn.executable("fd") == 0 then
		vim.notify("Directory picker requires fd", vim.log.levels.ERROR)
		on_select(cwd)
		return
	  end
	  vim.system(cmd, { cwd = cwd }, function(result)
		vim.schedule(function()
		  if result.code ~= 0 then
			vim.notify(result.stderr or "Directory scan failed", vim.log.levels.ERROR)
			on_select(cwd)
			return
		  end
		  local dirs = vim.split(result.stdout, "\0", { plain = true, trimempty = true })
		  table.sort(dirs, function(a, b)
			local _, depth_a = a:gsub("/", "")
			local _, depth_b = b:gsub("/", "")
			return depth_a < depth_b or (depth_a == depth_b and a < b)
		  end)
		  table.insert(dirs, 1, "..")
		  table.insert(dirs, 1, ".")
		  fzf.fzf_exec(dirs, {
			cwd = cwd,
			prompt = "Directory> ",
			previewer = false,
			fzf_opts = { ["--scheme"] = "path", ["--tiebreak"] = "index", ["--no-multi"] = true, ["--read0"] = true, ["--print0"] = true },
			actions = {
			  ["default"] = function(selected)
				local target = vim.fn.simplify(cwd .. "/" .. selected[1])
				if vim.fn.isdirectory(target) == 0 then
				  vim.notify("Directory no longer exists: " .. target, vim.log.levels.ERROR)
				  target = cwd
				end
				on_select(target)
			  end,
			  ["esc"] = function() on_select(cwd) end,
			  ["ctrl-c"] = function() on_select(cwd) end,
			},
		  })
		end)
	  end)
	end

	local function go_to_directory(_, opts)
	  local query = fzf.get_last_query()
	  pick_directory(opts, function(cwd) change_directory(opts, cwd, query) end)
	end

	local function parse_filetypes(value, opts)
	  local args = {}
	  local globs = {}

	  for filter in value:gmatch("[^,]+") do
		filter = vim.trim(filter)
		if filter ~= "" then
		  local glob
		  if filter:sub(1, 1) == "." then
			glob = "*" .. filter
		  elseif not filter:find(".", 1, true)
			  and not filter:find("*", 1, true)
			  and not filter:find("?", 1, true)
			  and not filter:find("/", 1, true)
			  and not filter:find("\\", 1, true) then
			glob = "*." .. filter
		  else
			glob = filter
		  end
		  table.insert(globs, glob)
		  table.insert(args, opts.glob_flag .. " " .. vim.fn.shellescape(glob))
		end
	  end

	  return table.concat(args, " "), globs
	end

	local function filter_files(_, opts)
	  local query = fzf.get_last_query()
	  vim.ui.input({ prompt = "Filetypes (lua, .vim, *.ts; empty clears): ", default = opts.filetypes or "" }, function(value)
		local new_opts = vim.deepcopy(opts.__call_opts or {})
		new_opts.cwd, new_opts.query = opts.cwd, query
		new_opts.hidden, new_opts.no_ignore, new_opts.follow = opts.hidden, opts.no_ignore, opts.follow
		if value ~= nil then
		  new_opts.filetypes = value
		  local args = parse_filetypes(value, { glob_flag = "--glob" })
		  if args ~= "" then
			new_opts.cmd = "rg " .. (opts.rg_opts or "--files --color=never") .. " " .. args
		  else
			new_opts.cmd = nil
		  end
		end
		fzf.files(new_opts)
	  end)
	end

	local custom_actions = {
	  files = {
		["default"] = fzf.actions.file_edit_or_qf,
		["ctrl-s"]  = actions.file_split,
		["ctrl-v"]  = actions.file_vsplit,
		["ctrl-t"]  = actions.file_tabedit,
		["alt-t"]   = { fn = filter_files, header = "filter filetypes" },
		["alt-q"]   = actions.file_sel_to_qf,
		["alt-Q"]   = actions.file_sel_to_ll,
		["alt-i"]   = actions.toggle_ignore,
		["alt-h"]   = actions.toggle_hidden,
		["alt-f"]   = actions.toggle_follow,
		["ctrl-p"]  = climb_up,
		["alt-p"]   = go_to_file_directory,
		["alt-r"]   = go_to_git_root,
		["alt-d"]   = { fn = go_to_directory, header = "choose directory" },
	  },
	  grep = {
		["default"] = fzf.actions.file_edit_or_qf,
		["ctrl-s"]  = actions.file_split,
		["ctrl-v"]  = actions.file_vsplit,
		["ctrl-t"]  = actions.file_tabedit,
		["alt-q"]   = actions.file_sel_to_qf,
		["alt-Q"]   = actions.file_sel_to_ll,
		["alt-i"]   = actions.toggle_ignore,
		["alt-h"]   = actions.toggle_hidden,
		["alt-f"]   = actions.toggle_follow,
		["ctrl-p"]  = climb_up,
		["alt-p"]   = go_to_file_directory,
		["alt-r"]   = go_to_git_root,
		["alt-d"]   = { fn = go_to_directory, header = "choose directory" },
	  }
	}
	local custom_keymap = require('fzf-lua').defaults.keymap
	custom_keymap.fzf["ctrl-q"] = "select-all+accept"

	local function live_grep_with_filetypes(call_opts)
	  local base_opts = vim.deepcopy(call_opts or {})
	  local initial_search = base_opts.search or base_opts.query or ""
	  base_opts.search = nil
	  base_opts.query = nil

	  local state = {
		grep = initial_search,
		filetypes = "",
		fuzzy = "",
		active_mode = "grep",
		return_mode = "grep",
	  }

	  local open_grep, open_fuzzy, open_filetypes

	  local function last_query(fallback)
		local query = fzf.get_last_query()
		return type(query) == "string" and query or fallback
	  end

	  local function grep_glob_fn(query, opts)
		local args, globs = parse_filetypes(state.filetypes, opts)
		return query, args, globs
	  end

	  local function filetype_glob_fn(query, opts)
		local args, globs = parse_filetypes(query, opts)
		-- Avoid scanning every line when filetypes are entered before a grep query.
		local search = state.grep ~= "" and state.grep or "$^"
		return search, args, globs
	  end

	  local function picker_opts(extra)
		return vim.tbl_deep_extend("force", vim.deepcopy(base_opts), {
		  multiprocess = false,
		  rg_glob = true,
		  glob_separator = "^",
		  no_esc = true,
		}, extra)
	  end

	  local function capture_active_query()
		if state.active_mode == "grep" then
		  state.grep = last_query(state.grep)
		elseif state.active_mode == "fuzzy" then
		  state.fuzzy = last_query(state.fuzzy)
		else
		  state.filetypes = last_query(state.filetypes)
		end
	  end

	  local function reopen_active()
		if state.active_mode == "grep" then
		  open_grep()
		elseif state.active_mode == "fuzzy" then
		  open_fuzzy()
		else
		  open_filetypes()
		end
	  end

	  local function enter_filetypes()
		capture_active_query()
		state.return_mode = state.active_mode
		open_filetypes()
	  end

	  local function toggle_grep_fuzzy()
		capture_active_query()
		if state.active_mode == "grep" then
		  open_fuzzy()
		else
		  open_grep()
		end
	  end

	  local function climb_parent()
		capture_active_query()
		local cwd = base_opts.cwd or vim.uv.cwd()
		local parent = vim.fn.fnamemodify(cwd, ":h")
		if parent ~= cwd then
		  base_opts.cwd = parent
		end
		reopen_active()
	  end

	  local function toggle_option(name)
		return function(_, opts)
		  capture_active_query()
		  base_opts[name] = not opts[name]
		  reopen_active()
		end
	  end

	  local function mode_actions()
		local picker_actions = vim.deepcopy(custom_actions.grep)
		picker_actions["ctrl-p"] = { fn = climb_parent, reuse = true, header = "parent directory" }
		picker_actions["alt-p"] = {
		  fn = function(_, opts)
			capture_active_query()
			base_opts.cwd = file_directory(opts)
			reopen_active()
		  end,
		  reuse = true,
		  header = "current file directory",
		}
		picker_actions["alt-r"] = {
		  fn = function(_, opts)
			capture_active_query()
			base_opts.cwd = git_root_or_cwd(opts.cwd or vim.uv.cwd())
			reopen_active()
		  end,
		  reuse = true,
		  header = "git root",
		}
		picker_actions["alt-d"] = {
		  fn = function(_, opts)
			capture_active_query()
			pick_directory(opts, function(cwd)
			  base_opts.cwd = cwd
			  reopen_active()
			end)
		  end,
		  header = "choose directory",
		}
		picker_actions["alt-i"] = { fn = toggle_option("no_ignore"), reuse = true, header = "toggle ignore" }
		picker_actions["alt-h"] = { fn = toggle_option("hidden"), reuse = true, header = "toggle hidden" }
		picker_actions["alt-f"] = { fn = toggle_option("follow"), reuse = true, header = "toggle follow" }
		return picker_actions
	  end

	  local function main_actions()
		local picker_actions = mode_actions()
		picker_actions["ctrl-g"] = {
		  fn = toggle_grep_fuzzy,
		  reuse = true,
		  header = "toggle grep/fuzzy",
		}
		picker_actions["alt-t"] = {
		  fn = enter_filetypes,
		  reuse = true,
		  header = "edit filetypes",
		}
		return picker_actions
	  end

	  open_grep = function()
		state.active_mode = "grep"
		fzf.live_grep(picker_opts({
		  search = state.grep,
		  prompt = "Grep> ",
		  rg_glob_fn = grep_glob_fn,
		  actions = main_actions(),
		}))
	  end

	  open_fuzzy = function()
		state.active_mode = "fuzzy"
		fzf.grep(picker_opts({
		  search = state.grep ~= "" and state.grep or "$^",
		  query = state.fuzzy,
		  prompt = "Fuzzy> ",
		  rg_glob_fn = grep_glob_fn,
		  actions = main_actions(),
		}))
	  end

	  open_filetypes = function()
		state.active_mode = "filetype"
		local picker_actions = mode_actions()
		picker_actions["ctrl-g"] = false
		picker_actions["alt-t"] = {
		  fn = function()
			state.filetypes = last_query(state.filetypes)
			if state.return_mode == "fuzzy" then
			  open_fuzzy()
			else
			  open_grep()
			end
		  end,
		  reuse = true,
		  header = "return to search",
		}

		local opts = {
		  search = state.filetypes,
		  prompt = "Filetype> ",
		  exec_empty_query = true,
		  rg_glob_fn = filetype_glob_fn,
		  actions = picker_actions,
		}
		if state.return_mode == "fuzzy" and state.fuzzy ~= "" then
		  local preserve_fuzzy = "+transform-search(printf '%s\\n' " .. vim.fn.shellescape(state.fuzzy) .. ")"
		  opts.keymap = {
			fzf = {
			  start = preserve_fuzzy,
			  change = preserve_fuzzy,
			},
		  }
		end
		fzf.live_grep(picker_opts(opts))
	  end

	  open_grep()
	end

	function grep_git_root(args)
	  local opts = {
		cwd = get_git_root(),
	  }
	  if args ~= nil then
		opts.query = args
	  end
	  live_grep_with_filetypes(opts)
	end

	function rg_git_root()
	  opts = {
		  prompt = 'rg> ',
		  cwd = get_git_root(),
		  actions = custom_actions.files,
		  previewer = "builtin",
		  keymap = fzf.defaults.keymap,
		  fzf_opts = {
			  ['--multi'] = '',
			  ['--bind'] = 'alt-a:toggle-all',
		  },
	  }
	  opts.fn_transform = function(x)
		return fzf.make_entry.file(x, opts)
	  end
	  fzf.fzf_live(function(args)
		return 'rg --column --color=always ' .. args[1]
	  end, opts)
	end

	vim.api.nvim_set_keymap("n", "<C-b>", [[<Cmd>lua require"fzf-lua".buffers()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<C-\\>", [[<Cmd>lua require"fzf-lua".history()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<C-f>", [[<Cmd>lua require"fzf-lua".builtin()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<C-_>", [[<Cmd>lua require"fzf-lua".resume()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<C-p>", [[<Cmd>lua require"fzf-lua".files({cwd_prompt=false})<CR>]], {})
	vim.api.nvim_set_keymap("v", "<C-p>", [[<Cmd>lua require"fzf-lua".files({cwd_prompt=false,query=require"plugins.fzf".get_selection_escaped("en")})<CR>]], {})
	vim.api.nvim_set_keymap("n", "<M-p>", [[<Cmd>lua require"fzf-lua".files({cwd_prompt=false,cwd=vim.fn.expand("%:p:h")})<CR>]], {})
	vim.api.nvim_set_keymap("v", "<M-p>", [[<Cmd>lua require"fzf-lua".files({cwd_prompt=false,cwd=vim.fn.expand("%:p:h"),query=require"plugins.fzf".get_selection_escaped("en")})<CR>]], {})
	local function git_root_files(query)
	  local cwd = vim.fn.expand("%:p:h")
	  fzf.files({ cwd_prompt = false, cwd = git_root_or_cwd(cwd ~= "" and cwd or vim.uv.cwd()), query = query })
	end
	vim.keymap.set("n", "<M-r>", function() git_root_files() end, { desc = "Find files at Git root" })
	vim.keymap.set("v", "<M-r>", function()
	  git_root_files(require("plugins.fzf").get_selection_escaped("en"))
	end, { desc = "Find files at Git root with selection" })
	vim.keymap.set("n", "<M-l>", function()
	  live_grep_with_filetypes()
	end, { silent = true, desc = "Live grep" })
	vim.keymap.set("v", "<M-l>", function()
	  live_grep_with_filetypes({
		search = require("plugins.fzf").get_selection_escaped("en"),
	  })
	end, { silent = true, desc = "Live grep selection" })
	--vim.api.nvim_set_keymap("n", "<C-g>", [[<Cmd>lua require"fzf-lua".grep_project()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<F1>", [[<Cmd>lua require"fzf-lua".help_tags()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<M-z>", [[<Cmd>lua require"fzf-lua".resume()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<Space>f", [[<Cmd>lua require"fzf-lua".git_files()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<Space>a", [[<Cmd>lua grep_git_root()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<Space>A", [[<Cmd>lua rg_git_root()<CR>]], {})
	vim.api.nvim_set_keymap("n", "<Space>w", [[<Cmd>lua grep_git_root(vim.fn.expand("<cword>"))<CR>]], {})
	vim.api.nvim_set_keymap("v", "<Space>w", [[<Cmd>lua grep_git_root(require"plugins.fzf".get_selection_escaped("en"))<CR>]], {})

	vim.keymap.set({ "v", "i" }, "<C-x><C-f>",
	function() FzfLua.complete_path() end,
	{ silent = true, desc = "Fuzzy complete path" })

	vim.keymap.set({ "i" }, "<C-x><C-l>",
	function() FzfLua.complete_line() end,
	{ silent = true, desc = "Fuzzy complete line" })

	-- Change the 'Files in' and '>' part to a specific color
	vim.api.nvim_set_hl(0, "FzfLuaDirPart", { fg = "#ff9e64", bold = true, force = true })
	vim.api.nvim_set_hl(0, "FzfLuaFilePart", { fg = "#9ece6a", bold = true, force = true })

	local saved_ruler
	require("fzf-lua").setup({
	  winopts = function(opts)
		return {
		  fullscreen = true,
		  preview = { layout = 'vertical', vertical = "up:45%" },
		  on_create = function()
			local cwd = vim.fn.fnamemodify(opts.cwd or vim.fn.getcwd(), ':~')
			if saved_ruler == nil then saved_ruler = vim.o.ruler end
			vim.o.ruler = false
			-- The ruler starts halfway across the screen. Echo one line to avoid a hit-enter prompt.
			local text = 'FZF pwd: %<' .. vim.fn.strtrans(cwd):gsub('%%', '%%%%')
			local line = vim.api.nvim_eval_statusline(text, { maxwidth = vim.o.columns - 1 })
			vim.api.nvim_echo({ { line.str } }, false, {})
		  end,
		  on_close = function()
			if saved_ruler == nil then return end
			vim.o.ruler = saved_ruler
			vim.api.nvim_echo({}, false, {})
			saved_ruler = nil
		  end,
		}
	  end,
	  files = {
		cwd_prompt = false,
	  },
	  -- Other configuration...
	  actions = custom_actions,
	  keymap = custom_keymap,
	})
  end,
}
