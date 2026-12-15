-- Run from the repository root: nvim --headless -u NONE -l nvim/tests/fzf.lua
local query, setup_opts, last
local fzf = {
  actions = {},
  defaults = { keymap = { fzf = {} } },
  get_last_query = function() return query end,
  setup = function(opts) setup_opts = opts end,
}
local directory_picker
fzf.fzf_exec = function(items, opts) directory_picker = { items = items, opts = opts } end
for _, provider in ipairs({ "files", "grep", "live_grep" }) do
  fzf[provider] = function(opts) last = { provider = provider, opts = opts } end
end
package.loaded["fzf-lua"] = fzf
package.loaded["fzf-lua.actions"] = {}
dofile("nvim/lua/plugins/fzf.lua").config()

local original, echo = vim.o.ruler, vim.api.nvim_echo
local message
vim.api.nvim_echo = function(chunks) message = chunks[1] and chunks[1][1] end
setup_opts.winopts({ cwd = '/tmp/100% done' }).on_create()
assert(not vim.o.ruler and message == 'FZF pwd: /tmp/100% done')
local parent = setup_opts.winopts({ cwd = '/tmp' })
parent.on_create()
assert(message == 'FZF pwd: /tmp')
setup_opts.winopts({ cwd = '/tmp/' .. string.rep('x', vim.o.columns) }).on_create()
assert(vim.fn.strdisplaywidth(message) < vim.o.columns)
parent.on_close()
assert(vim.o.ruler == original and not message)
vim.api.nvim_echo = echo

local context = { bname = "/tmp/project with spaces/src/main.lua" }
query = "needle"
for _, provider in ipairs({ "files", "grep" }) do
  local opts = { cwd = "/tmp/elsewhere", __CTX = context, __resume_key = provider, search = "text" }
  setup_opts.actions[provider]["alt-p"]({}, opts)
  assert(last.provider == provider)
  assert(last.opts.cwd == "/tmp/project with spaces/src")
  assert(last.opts.query == "needle")
  if provider == "grep" then assert(last.opts.search == "text") end
  setup_opts.actions[provider]["ctrl-p"]({}, opts)
  assert(last.opts.cwd == "/tmp")
end
local source_dir = vim.fn.tempname()
assert(vim.fn.mkdir(source_dir) == 1)
vim.cmd.split()
local source_win = vim.api.nvim_get_current_win()
vim.cmd.lcd(vim.fn.fnameescape(source_dir))
local empty_buffer_dir = vim.fn.expand("%:p:h")
vim.cmd.wincmd("p")
setup_opts.actions.files["alt-p"]({}, { cwd = "/tmp", __CTX = { bname = "", winid = source_win } })
assert(last.opts.cwd == empty_buffer_dir, "unnamed buffers must use the source window's working directory")
vim.api.nvim_win_close(source_win, false)
assert(vim.fn.delete(source_dir, "d") == 0)

local rhs = vim.fn.maparg("<C-l>", "n", false, true)
rhs.callback()
local function act(key, value)
  query = value
  local opts = last.opts
  opts.__CTX = context
  opts.actions[key].fn({}, opts)
end
act("alt-p", "search text")
assert(last.provider == "live_grep" and last.opts.search == "search text")
assert(last.opts.cwd == "/tmp/project with spaces/src")
act("alt-t", "search text")
act("alt-p", "lua, .vim")
assert(last.opts.prompt == "Filetype> " and last.opts.search == "lua, .vim")
act("alt-t", "lua, .vim")
act("ctrl-g", "search text")
act("alt-p", "fuzzy text")
assert(last.provider == "grep" and last.opts.query == "fuzzy text")
assert(last.opts.search == "search text")
assert(last.opts.cwd == "/tmp/project with spaces/src")
local _, _, globs = last.opts.rg_glob_fn("search text", { glob_flag = "--glob" })
assert(vim.deep_equal(globs, { "*.lua", "*.vim" }), "filetype filters must survive directory changes")
print("PASS: picker Alt-P preserves file/grep queries, fuzzy mode and filetypes; Ctrl-P still climbs")

local outside = vim.fn.tempname()
local root = outside .. "/repo with spaces"
local subdir = root .. "/src"
assert(vim.fn.mkdir(subdir, "p") == 1)
assert(vim.system({ "git", "-C", root, "init", "--quiet" }):wait().code == 0)

vim.api.nvim_buf_set_name(0, subdir .. "/main.lua")
vim.fn.maparg("<M-r>", "n", false, true).callback()
assert(last.provider == "files" and last.opts.cwd == root)
assert(vim.fn.maparg("<M-r>", "v", false, true).callback)

query = "needle"
for _, provider in ipairs({ "files", "grep" }) do
  local action = setup_opts.actions[provider]["alt-r"]
  action({}, { cwd = subdir, __resume_key = provider, search = "text" })
  assert(last.provider == provider and last.opts.cwd == root and last.opts.query == "needle")
  action({}, { cwd = outside, __resume_key = provider })
  assert(last.opts.cwd == outside, "outside Git, keep the picker directory")
end

rhs.callback()
act("alt-t", "search text")
last.opts.cwd = subdir
act("alt-r", "lua, .vim")
assert(last.opts.cwd == root and last.opts.prompt == "Filetype> " and last.opts.search == "lua, .vim")
act("alt-t", "lua, .vim")
act("ctrl-g", "search text")
last.opts.cwd = subdir
act("alt-r", "fuzzy text")
assert(last.opts.cwd == root and last.provider == "grep" and last.opts.query == "fuzzy text")
assert(last.opts.search == "search text")
print("PASS: Alt-R uses the Git root and preserves picker mode and query")

local original_input = vim.ui.input
local response, prompt_default
vim.ui.input = function(opts, callback)
  prompt_default = opts.default
  callback(response)
end
local function filter_files(value, opts)
  response = value
  opts = opts or last.opts
  opts.rg_opts = "--files --color=never"
  opts.__call_opts = vim.deepcopy(opts)
  setup_opts.actions.files["alt-t"].fn({}, opts)
  return last.opts
end
query = "main"
local filtered = filter_files("lua, .vim", { cwd = subdir, hidden = true, no_ignore = true, follow = true })
assert(last.provider == "files" and filtered.cwd == subdir and filtered.query == "main")
assert(filtered.hidden and filtered.no_ignore and filtered.follow)
assert(filtered.filetypes == "lua, .vim" and filtered.cmd:find("--glob '*.lua'", 1, true))
assert(vim.fn.writefile({}, subdir .. "/main.lua") == 0)
assert(vim.fn.writefile({}, subdir .. "/other.vim") == 0)
assert(vim.fn.writefile({}, subdir .. "/excluded.txt") == 0)
local result = vim.system({ "sh", "-c", filtered.cmd }, { cwd = subdir, text = true }):wait()
assert(result.code == 0, result.stderr)
local files = vim.split(vim.trim(result.stdout), "\n")
table.sort(files)
assert(vim.deep_equal(files, { "main.lua", "other.vim" }), "filetype globs must filter real file listings")
setup_opts.actions.files["ctrl-p"]({}, { cwd = subdir, __call_opts = filtered, __resume_key = "files" })
assert(last.opts.cwd == root and last.opts.cmd == filtered.cmd, "directory changes must retain filters")
local cancelled = filter_files(nil)
assert(prompt_default == "lua, .vim" and cancelled.cmd == filtered.cmd, "cancel must retain the filter")
local cleared = filter_files("  ")
assert(cleared.cmd == nil and cleared.query == "main", "empty input must clear the filter, not the search")
local unsafe = filter_files("*.lua'; echo injected; #", { cwd = subdir })
local expected = "rg --files --color=never --glob " .. vim.fn.shellescape("*.lua'; echo injected; #")
assert(unsafe.cmd == expected, "filetype input must be shell escaped")
vim.ui.input = original_input

local nested = root .. "/a/deep dir"
assert(vim.fn.mkdir(nested, "p") == 1)
assert(vim.fn.mkdir(root .. "/.hidden") == 1)
local function open_directory_picker(action, opts)
  directory_picker = nil
  action.fn({}, opts)
  assert(vim.wait(5000, function() return directory_picker ~= nil end), "directory picker must open")
  return directory_picker
end
for _, provider in ipairs({ "files", "grep" }) do
  query = "original query"
  local opts = { cwd = root, __resume_key = provider, search = "grep text", __call_opts = { cmd = "custom files command" } }
  local picker = open_directory_picker(setup_opts.actions[provider]["alt-d"], opts)
  assert(vim.deep_equal(picker.items, { ".", "..", "a/", "src/", "a/deep dir/" }), "shallower directories must come first: " .. vim.inspect(picker.items))
  assert(picker.opts.fzf_opts["--scheme"] == "path" and picker.opts.fzf_opts["--tiebreak"] == "index")
  query = "directory query"
  picker.opts.actions.default({ "a/deep dir/" })
  assert(last.provider == provider and vim.fn.simplify(last.opts.cwd .. "/") == nested .. "/")
  assert(last.opts.query == "original query", "directory search must not replace the original query")
  if provider == "files" then assert(last.opts.cmd == opts.__call_opts.cmd) end
  if provider == "grep" then assert(last.opts.search == "grep text") end
  picker.opts.actions.esc()
  assert(vim.fn.simplify(last.opts.cwd .. "/") == root .. "/", "cancel must restore the original directory")
  picker.opts.actions.default({ ".." })
  assert(vim.fn.simplify(last.opts.cwd .. "/") == outside .. "/", "parent entry must move up")
end
local hidden_picker = open_directory_picker(setup_opts.actions.files["alt-d"], { cwd = root, hidden = true })
assert(vim.tbl_contains(hidden_picker.items, ".hidden/"), "directory picker must honor hidden files toggle")

rhs.callback()
act("alt-t", "search text")
act("alt-t", "lua, .vim")
act("ctrl-g", "search text")
last.opts.cwd = root
query = "fuzzy text"
local picker = open_directory_picker(last.opts.actions["alt-d"], last.opts)
query = "deep"
picker.opts.actions.default({ "a/deep dir/" })
assert(last.provider == "grep" and last.opts.query == "fuzzy text" and last.opts.search == "search text")
assert(vim.fn.simplify(last.opts.cwd .. "/") == nested .. "/")
local _, _, directory_globs = last.opts.rg_glob_fn("search text", { glob_flag = "--glob" })
assert(vim.deep_equal(directory_globs, { "*.lua", "*.vim" }), "Alt-D must retain filetypes and fuzzy mode")
act("alt-t", "fuzzy text")
query = "lua, .vim"
picker = open_directory_picker(last.opts.actions["alt-d"], last.opts)
picker.opts.actions["ctrl-c"]()
assert(last.opts.prompt == "Filetype> " and last.opts.search == "lua, .vim", "cancel must restore filetype mode")
local system, executable, notify = vim.system, vim.fn.executable, vim.notify
local error_message
vim.notify = function(message) error_message = message end
vim.fn.executable = function() return 0 end
setup_opts.actions.files["alt-d"].fn({}, { cwd = root })
assert(error_message == "Directory picker requires fd" and last.provider == "files")
vim.fn.executable = executable
vim.system = function(_, _, callback) callback({ code = 1, stderr = "scan failed" }) end
error_message = nil
setup_opts.actions.files["alt-d"].fn({}, { cwd = root })
assert(vim.wait(1000, function() return error_message ~= nil end))
assert(error_message == "scan failed" and last.provider == "files", "scan failure must restore the original picker")
vim.system, vim.notify = system, notify
print("PASS: Alt-D lists directories by depth, honors hidden toggle, preserves queries/filters/modes, and handles cancel/parent")
assert(vim.fn.delete(outside, "rf") == 0)
print("PASS: files Alt-T filters filetypes, preserves query/options/directory, handles cancel/clear and escapes input")
