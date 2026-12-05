-- lua/windows.lua

local terminal = require('terminal')
local claude   = require('claude_panel')

-- ─── Startup layout ───────────────────────────────────────────────────────────

vim.api.nvim_create_autocmd('VimEnter', {
  once = true,
  callback = function()
    if #vim.api.nvim_list_wins() == 1 then
      vim.cmd('vsplit')
      vim.cmd('wincmd h')
    end
    terminal.create_layout()
    terminal.load_project()
  end,
})

-- ─── Kill buffer (Ctrl+K) ────────────────────────────────────────────────────

vim.keymap.set('n', '<C-k>', function()
  local buf = vim.api.nvim_get_current_buf()
  if buf == terminal.term_buf or claude.is_buf(buf) then return end
  -- A Claude diff proposal: killing it means rejecting it.
  if vim.b[buf].claudecode_diff_tab_name then vim.cmd('ClaudeCodeDiffDeny') ; return end
  local bufs = vim.fn.getbufinfo({ buflisted = 1 })
  if #bufs > 1 then vim.cmd('bprevious') else vim.cmd('enew') end
  vim.api.nvim_buf_delete(buf, { force = false })
end, { noremap = true, silent = true, desc = 'Kill buffer' })

-- ─── Close window (Ctrl+Shift+K) ─────────────────────────────────────────────

vim.keymap.set('n', '<C-S-k>', function()
  local cur = vim.api.nvim_get_current_win()
  if cur == terminal.term_win then
    vim.notify('Cannot close the terminal panel. Use Alt+\\ to split above it.',
               vim.log.levels.INFO)
    return
  end
  -- Closing the Claude panel only hides it; Claude keeps running.
  if claude.is_win(cur) then claude.hide() ; return end
  -- An editor lent to a Claude diff: reject the diff, keep your window.
  if claude.is_diff_host(cur) then vim.cmd('ClaudeCodeDiffDeny') ; return end
  if #vim.api.nvim_list_wins() <= 1 then
    vim.notify('Cannot close the last window.', vim.log.levels.WARN)
    return
  end
  vim.ui.input({ prompt = 'Close this window? [y/N]: ' }, function(answer)
    if answer and answer:lower() == 'y' then vim.cmd('close') end
  end)
end, { noremap = true, silent = true, desc = 'Close window (with confirmation)' })

-- ─── Vertical split (Ctrl+\) ─────────────────────────────────────────────────

vim.keymap.set('n', '<C-Bslash>', function()
  if vim.api.nvim_get_current_win() == terminal.term_win then
    vim.notify('Use Alt+\\ to split above the terminal panel.', vim.log.levels.INFO)
    return
  end
  if claude.is_win(vim.api.nvim_get_current_win()) then
    vim.notify('Split from an editor window, not the Claude panel.', vim.log.levels.INFO)
    return
  end
  vim.cmd('vsplit')
  vim.cmd('wincmd h')
end, { noremap = true, silent = true, desc = 'Split vertically' })

-- ─── Horizontal split / layout recovery (Alt+\) ──────────────────────────────
--
-- From the terminal panel: creates an editor window above, resets terminal
-- to compact height, and clears the inherited winhl so the new editor has
-- the normal background (not the darker terminal colour).
--
-- From any editor window: standard horizontal split.

local function clear_editor_win_style(win)
  -- Unset winhl so the window uses the global Normal highlight instead of
  -- TermPanelNormal which it may have inherited from the terminal window.
  vim.api.nvim_set_option_value('winhl',          '',     { win = win })
  vim.api.nvim_set_option_value('number',         true,   { win = win })
  vim.api.nvim_set_option_value('relativenumber', true,   { win = win })
  vim.api.nvim_set_option_value('signcolumn',     'yes',  { win = win })
  vim.api.nvim_set_option_value('wrap',           false,  { win = win })
  -- Set on the Claude panel; matters if a preset reuses that window.
  vim.api.nvim_set_option_value('winfixwidth',    false,  { win = win })
end

vim.keymap.set('n', '<M-Bslash>', function()
  local cur = vim.api.nvim_get_current_win()
  if claude.is_win(cur) then
    vim.notify('Split from an editor window, not the Claude panel.', vim.log.levels.INFO)
    return
  end
  if cur == terminal.term_win then
    vim.cmd('aboveleft split')
    local new_win = vim.api.nvim_get_current_win()
    -- Reset terminal to compact height.
    terminal.set_height(terminal.SMALL_HEIGHT)
    terminal.expanded = false
    terminal.last_editor_win = new_win
    -- Replace terminal buffer if the new window inherited it.
    if vim.api.nvim_win_get_buf(new_win) == terminal.term_buf then
      vim.cmd('enew')
    end
    -- Clear terminal styling from the new editor window.
    clear_editor_win_style(new_win)
  else
    vim.cmd('split')
    -- Also clear styling on the resulting window just in case.
    clear_editor_win_style(vim.api.nvim_get_current_win())
  end
end, { noremap = true, silent = true, desc = 'Horizontal split / recover layout' })

-- ─── Layout presets (Alt+0 / Alt+1 / Alt+2 / Alt+3) ──────────────────────────
--
-- Every preset starts by collapsing to a single editor window built from the
-- window the cursor is on (keeping its buffer, cursor and view).  From the
-- terminal panel, the last editor window is used instead, or any other
-- editor window, or failing that the terminal window itself is reused with
-- some other listed buffer.

local function is_editor_win(w)
  return vim.api.nvim_win_is_valid(w)
     and vim.api.nvim_win_get_config(w).relative == ''
     and vim.api.nvim_win_get_buf(w) ~= terminal.term_buf
     and not claude.is_buf(vim.api.nvim_win_get_buf(w))
end

local function pick_editor_win()
  local cur = vim.api.nvim_get_current_win()
  if is_editor_win(cur) then return cur end
  local last = terminal.last_editor_win
  if last and is_editor_win(last) then return last end
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if is_editor_win(w) then return w end
  end
end

local function collapse_to_single_window()
  local keep = pick_editor_win()

  if keep then
    vim.api.nvim_set_current_win(keep)
  else
    keep = vim.api.nvim_get_current_win()
    local alt
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(b) and b ~= terminal.term_buf
         and vim.bo[b].buflisted then
        alt = b ; break
      end
    end
    if alt then vim.api.nvim_win_set_buf(keep, alt) else vim.cmd('enew') end
  end

  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if w ~= keep then pcall(vim.api.nvim_win_close, w, true) end
  end

  clear_editor_win_style(keep)
  terminal.last_editor_win = keep
end

-- The Claude panel survives every preset: if it was showing, it is put back
-- as a full-height column on the right once the preset is built.  Claude
-- itself keeps running either way.
local function keep_claude(layout)
  return function()
    -- Reject any open Claude diff first, so an editor lent to it gets its
    -- file back before the layout is rebuilt from it.
    local diff = package.loaded['claudecode.diff']
    if diff then
      pcall(diff.close_pending_diffs, 'layout preset')
      pcall(diff.close_rejected_diffs, 'layout preset')
    end
    local had = claude.is_visible()
    layout()
    if had then claude.reattach() end
  end
end

-- Alt+0: one editor, no terminal.  The shell keeps running in its hidden
-- buffer; Ctrl+T / Ctrl+Shift+T / Home bring the panel back.
vim.keymap.set({ 'n', 'v', 'i', 't' }, '<M-0>', keep_claude(collapse_to_single_window),
  { noremap = true, silent = true, desc = 'Layout: 1 window, no terminal' })

-- Alt+1: one editor with the compact terminal panel under it.
local function single_with_terminal_layout()
  collapse_to_single_window()
  local editor = vim.api.nvim_get_current_win()

  terminal.ensure()

  vim.api.nvim_set_current_win(editor)
  terminal.set_height(terminal.SMALL_HEIGHT)
  terminal.expanded = false
end

vim.keymap.set({ 'n', 'v', 'i', 't' }, '<M-1>', keep_claude(single_with_terminal_layout),
  { noremap = true, silent = true, desc = 'Layout: 1 window + terminal' })

-- Alt+2: two side-by-side editors, no terminal.  Focus stays on the left one.
local function two_window_layout()
  collapse_to_single_window()

  vim.cmd('vsplit')
  vim.cmd('wincmd h')

  terminal.last_editor_win = vim.api.nvim_get_current_win()
end

vim.keymap.set({ 'n', 'v', 'i', 't' }, '<M-2>', keep_claude(two_window_layout),
  { noremap = true, silent = true, desc = 'Layout: 2 windows, no terminal' })

-- Alt+3: two side-by-side editors, terminal under the left one (the
-- default startup layout).
local function two_with_terminal_layout()
  two_window_layout()

  -- Re-open the terminal panel under the left column (restarting the shell
  -- if it exited).  Focus stays on the left editor.
  terminal.ensure()

  vim.cmd('wincmd =')
  terminal.set_height(terminal.SMALL_HEIGHT)
end

vim.keymap.set({ 'n', 'v', 'i', 't' }, '<M-3>', keep_claude(two_with_terminal_layout),
  { noremap = true, silent = true, desc = 'Layout: 2 windows + terminal' })

-- ─── Claude Code panel (Alt+C / Alt+Shift+C / \a…) ───────────────────────────
--
-- A full-height Claude Code terminal on the right (claude_panel.lua, driven by
-- claudecode.nvim).  Closing it only hides it; the session keeps running.

-- Alt+C: focus toggle, like Ctrl+T for the shell -- from anywhere, jump into
-- Claude (starting or restarting it if needed); from Claude, jump back.
vim.keymap.set({ 'n', 'i', 't' }, '<M-c>', claude.focus_toggle,
  { noremap = true, silent = true, desc = 'Claude: focus toggle' })

-- Alt+Shift+C: show / hide the panel without moving focus.
vim.keymap.set({ 'n', 'i', 't' }, '<M-C>', claude.toggle_visible,
  { noremap = true, silent = true, desc = 'Claude: show / hide panel' })

-- Alt+C on a selection: send it to Claude as an @-mention and focus Claude.
vim.keymap.set('v', '<M-c>', '<Cmd>ClaudeCodeSend<CR>',
  { noremap = true, silent = true, desc = 'Claude: send selection' })

local function claude_cmd(lhs, cmd, desc)
  vim.keymap.set('n', lhs, '<Cmd>' .. cmd .. '<CR>',
    { noremap = true, silent = true, desc = 'Claude: ' .. desc })
end

claude_cmd('<leader>ab', 'ClaudeCodeAdd %',            'add current file')
claude_cmd('<leader>aa', 'ClaudeCodeDiffAccept',       'accept diff')
claude_cmd('<leader>ad', 'ClaudeCodeDiffDeny',         'deny diff')
claude_cmd('<leader>ar', 'ClaudeCodeOpen --resume',    'resume a session')
claude_cmd('<leader>aC', 'ClaudeCodeOpen --continue',  'continue last session')

-- Like :ClaudeCodeSelectModel, but opens with :ClaudeCodeOpen so a visible
-- panel is never toggled away.
vim.keymap.set('n', '<leader>am', function()
  local models = require('claudecode').state.config.models or {}
  vim.ui.select(models, {
    prompt      = 'Claude model: ',
    format_item = function(m) return m.name end,
  }, function(choice)
    if choice then vim.cmd('ClaudeCodeOpen --model ' .. choice.value) end
  end)
end, { noremap = true, silent = true, desc = 'Claude: pick model' })

-- ─── Goto definition ─────────────────────────────────────────────────────────
--
-- Some servers (e.g. ols on an `import` line, which can resolve to every
-- file in the imported package) report more than one location, which trips
-- Neovim's default "multiple results -> quickfix" behaviour. Mirror what
-- Ctrl+] does for multi-match tags: jump straight to the first match instead
-- of stopping on a list.

local function goto_definition_on_list(options)
  local item = options.items[1]
  if not item then return end
  vim.cmd("normal! m'")   -- so Ctrl+O comes back, like the built-in jump
  vim.cmd('edit ' .. vim.fn.fnameescape(item.filename))
  vim.api.nvim_win_set_cursor(0, { item.lnum, item.col - 1 })
end

-- Floating windows (signature help, hover, diagnostic popups) are skipped:
-- landing in one opened the definition inside the popup, and since Neovim
-- remembers window options per buffer, the file then kept the popup's
-- 'nonumber' in the real editor too.
local function other_editor_win()
  local cur     = vim.api.nvim_get_current_win()
  local editors = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if is_editor_win(w) then table.insert(editors, w) end
  end
  if #editors < 2 then return nil end
  for i, w in ipairs(editors) do
    if w == cur then return editors[(i % #editors) + 1] end
  end
end

vim.keymap.set('n', '<C-CR>', function()
  local buf    = vim.api.nvim_get_current_buf()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local target = other_editor_win()
  if target then
    vim.api.nvim_set_current_win(target)
  else
    vim.cmd('vsplit')
  end
  vim.api.nvim_win_set_buf(0, buf)
  vim.api.nvim_win_set_cursor(0, cursor)
  vim.lsp.buf.definition({ on_list = goto_definition_on_list })
end, { noremap = true, silent = true, desc = 'Goto definition in other panel' })

vim.keymap.set('n', '<C-S-CR>', function()
  vim.lsp.buf.definition({ on_list = goto_definition_on_list })
end, { noremap = true, silent = true, desc = 'Goto definition in same panel' })
