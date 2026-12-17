-- lua/options.lua

-- ─── Clipboard  ─────────────────────────────────────────────────────────────

vim.opt.clipboard    = "unnamedplus"

-- ─── Line Numbers  ───────────────────────────────────────────────────────────

vim.wo.number         = true
vim.wo.relativenumber = true

-- Neovim remembers window options per buffer, so a file once shown in a
-- floating window (minimal style, no numbers) would bring 'nonumber' with it
-- into the next real window that opens it.  Turn numbers back on whenever a
-- file buffer lands in a non-floating window.
vim.api.nvim_create_autocmd('BufWinEnter', {
  callback = function()
    if vim.bo.buftype == '' and vim.api.nvim_win_get_config(0).relative == '' then
      vim.wo.number         = true
      vim.wo.relativenumber = true
    end
  end,
})

-- ─── Neovide Fonts────────────────────────────────────────────────────────────

local font_name = "JetBrains Mono"
vim.o.guifont = font_name .. ":h10"

-- ─── Other Neovide Graphics ──────────────────────────────────────────────────

vim.g.neovide_cursor_animation_length = 0.075
vim.g.neovide_scroll_animation_length = 0.125
vim.g.neovide_cursor_trail_size = 0.2

-- ─── Indentation ─────────────────────────────────────────────────────────────

vim.opt.expandtab   = true
vim.opt.shiftwidth  = 4
vim.opt.tabstop     = 4
vim.opt.softtabstop = 4
vim.opt.autoindent  = true
vim.opt.smartindent = true

-- ─── Word wrap OFF by default ────────────────────────────────────────────────
-- Horizontal scrolling is enabled; the view pans as the cursor moves.

vim.opt.wrap          = false
vim.opt.sidescroll    = 1
vim.opt.sidescrolloff = 8

-- ─── Search ──────────────────────────────────────────────────────────────────

vim.opt.hlsearch  = true
vim.opt.incsearch = true

-- ─── Cursorline only in the focused editor window ────────────────────────────
-- Editor window = normal file buffer (buftype '') in a non-floating window, so
-- the terminal panel and Telescope/other popups never get a cursorline.

vim.api.nvim_create_autocmd({ 'VimEnter', 'WinEnter', 'BufWinEnter', 'TermOpen' }, {
  callback = function()
    vim.wo.cursorline = vim.bo.buftype == ''
      and vim.api.nvim_win_get_config(0).relative == ''
  end,
})
vim.api.nvim_create_autocmd('WinLeave', {
  callback = function() vim.wo.cursorline = false end,
})

-- ─── Shada / MRU ─────────────────────────────────────────────────────────────

vim.opt.shada = "!,'1000,<50,s10,h"

-- ─── Extra filetypes ─────────────────────────────────────────────────────────
--
-- Neovim doesn't detect HLSL; the name must match nvim-treesitter's 'hlsl'
-- parser.  .fx / .fxh are D3D effect files (HLSL plus technique blocks).

vim.filetype.add({
  extension = { hlsl = 'hlsl', hlsli = 'hlsl', fx = 'hlsl', fxh = 'hlsl' },
})

-- ─── Enforce indent + no comment continuation after ALL filetype plugins ─────
--
-- Many bundled filetype plugins (css, scss, lua, etc.) set their own
-- shiftwidth and re-add 'r'/'o' to formatoptions.  This autocmd fires last
-- (BufEnter covers both initial load and switching to an already-open buffer)
-- and forcibly re-applies our preferences.

vim.api.nvim_create_autocmd({ 'FileType' }, {
  pattern  = '*',
  callback = function()
    if vim.bo.filetype == 'odin' then
      vim.opt_local.expandtab   = false
      vim.opt_local.shiftwidth  = 4
      vim.opt_local.tabstop     = 4
      vim.opt_local.softtabstop = 0
    else
      vim.opt_local.expandtab   = true
      vim.opt_local.shiftwidth  = 4
      vim.opt_local.tabstop     = 4
      vim.opt_local.softtabstop = 4
    end
    vim.opt_local.formatoptions:remove({ 'c', 'r', 'o' })
  end,
})
