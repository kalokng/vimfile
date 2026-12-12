# AGENTS.md

Personal Vim + Neovim configuration, shared by both editors.

## Layout

- `_vimrc`, `_gvimrc`, `vimfiles/` — Vim config and plugins.
- `nvim/` — Neovim config (lazy.nvim, Lua). `nvim.sh` symlinks it to `~/.config/nvim`.
- `nvim/init.vim` — entry point; sources `ordinary.vim`, or `vscode.vim` when `g:vscode` exists.
- `nvim/lua/plugins/*.lua` — lazy.nvim specs, auto-imported by `nvim/lua/plugins/plugins.lua`.
- `nvim/lua/config/*.lua` — plain config modules, `require`d from `ordinary.vim`.
- `gitblame/` — local git blame plugin (Lua + `git` CLI).

## Tests

Run from the repository root; they are headless and print `PASS: ...` on success.

```bash
nvim --headless -u NONE -l nvim/tests/file-jump.lua
nvim --headless -u NONE -l nvim/tests/fzf.lua
nvim --headless -u NONE -l nvim/tests/gitblame.lua
nvim --headless -u NONE -l nvim/tests/term-close.lua
```

Add a test for any non-trivial Lua behavior change.

## Style

- VimL files: tab indentation.
- Lua files: match the file's existing indentation (tabs in `lualine.lua`, spaces in most plugin specs).
- Keep the config portable: macOS, Linux, WSL, Windows (`nvim.bat`).
- Do not commit `nvim/plugged/`, `lazy-lock.json`, or `.pi/` (see `.gitignore`).

## Known system workaround

Neovim 0.13's `runtime/plugin/dir.lua` crashes (`Invalid buffer id`) when nerdtree's `BufEnter` wipes a directory buffer. A local guard was added at:

`/opt/homebrew/Cellar/neovim/0.13.0/share/nvim/runtime/plugin/dir.lua:38`

It is overwritten by `brew upgrade neovim`; the upstream fix is neovim/neovim#43178.

## Gotchas

- `nvim/init.vim` is the entry point, not `init.lua`.
- lazy.nvim is lazy: a plugin's `config` may not run until its command or key is used.
- `nvim/ordinary.vim` is sourced by both Vim and Neovim; keep it VimL-compatible.
