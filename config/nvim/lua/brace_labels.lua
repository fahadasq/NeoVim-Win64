-- lua/brace_labels.lua
--
-- While the cursor is inside a block, shows the statement that opened it after
-- its closing brace, as virtual text (nothing is written to the file):
--
--     if expression > 0
--     {
--       do_stuff()
--     } // if expression > 0
--
-- All blocks around the cursor are labeled, from the innermost to the function
-- or type; blocks the cursor is not in never are.
--
-- Works in every language that has a treesitter parser and uses { }, with the
-- brace on its own line or at the end of the statement.
--
-- Alt+B (keymaps.lua) or :BraceLabelsToggle turns the labels off and on.

local M = {}

local PREFIX    = '// '
local MAX_WIDTH = 80    -- longer labels are cut with '…'
local MIN_LINES = 1     -- lines needed between the braces to get a label

local ODIN_CONTROL = {
  ['if'] = true, ['else'] = true, ['when'] = true, ['for'] = true,
  ['switch'] = true, ['#partial'] = true, ['#reverse'] = true, ['#unroll'] = true,
}

local ns      = vim.api.nvim_create_namespace('brace_labels')
local enabled = true

-- A faint gray, well below the theme's comments and text.  Raise it to make the
-- labels stand out more.
vim.api.nvim_set_hl(0, 'BraceLabel', { fg = '#56625f', default = true })

-- ─── Finding the opening statement ───────────────────────────────────────────

local function is_before(r1, c1, r2, c2)
  return r1 < r2 or (r1 == r2 and c1 < c2)
end

local function prev_non_comment(node)
  local prev = node:prev_sibling()
  while prev and prev:type():find('comment') do prev = prev:prev_sibling() end
  return prev
end

-- Whether `node` is just an item inside `parent` (a statement in a body, an
-- argument in a call, ...) instead of a part of the same statement.
local function is_item_of(node, parent, brace, buf)
  local ptype = parent:type()
  if not parent:parent() or ptype == 'ERROR' or ptype:find('preproc')
    or ptype:find('jsx') or ptype:find('element') then
    return true
  end

  local prev = prev_non_comment(node)
  if not prev then return false end

  local ntype = prev:type()
  if ntype == ',' or ntype == '(' or ntype == '[' then return true end

  -- `case x:` owns a block right after the colon, but not other statements.
  if ptype:find('case') or ptype:find('default') or ptype:find('label') then
    local nr, nc = node:start()
    local br, bc = brace:start()
    return not (ntype == ':' and nr == br and nc == bc)
  end

  -- Something with a body came first: `if {} else {}`, or a member of parent.
  local pr, pc = prev:end_()
  if pc > 0 then
    local last = vim.api.nvim_buf_get_text(buf, pr, pc - 1, pr, pc, {})[1]
    if last == '}' and pr > prev:start() then return true end
  end
  while prev do
    if prev:type() == '{' then return true end
    prev = prev:prev_sibling()
  end
  return false
end

-- Text of `row` from `from` to `to` (byte columns) without comments.
local function code_text(root, buf, row, from, to)
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ''
  local text = line:sub(from + 1, to)
  while text:find('%S') do
    local last = from + #text:match('^.*%S') - 1
    local node = root:descendant_for_range(row, last, row, last + 1)
    while node and not node:type():find('comment') do node = node:parent() end
    if not node then break end
    local r, c = node:start()
    if r < row or c <= from then return '' end
    text = line:sub(from + 1, c)
  end
  return vim.trim((text:gsub('%s*\\%s*$', '')))
end

-- The statement that owns `brace`, on one line; nil for a bare block.
local function header(root, buf, brace)
  local br, bc = brace:start()

  -- Climb to the outermost node that is still the same statement.
  local node = brace:parent()
  local parent = node and node:parent()
  while parent and not is_item_of(node, parent, brace, buf) do
    node, parent = parent, parent:parent()
  end
  if not node then return end

  -- Leave out attributes: [numthreads(8, 8, 1)], [[nodiscard]], @(private)
  local start, skipped = node, false
  local child = node:child(0)
  while child and (child:type():find('attribute') or child:type():find('decorator')
      or child:type():find('comment')) and child:next_sibling() do
    child = child:next_sibling()
    start, skipped = child, true
  end

  -- Start at the beginning of the line (`x = Foo {`, `else if`), after the
  -- closing brace of a previous block (`} else {`).
  local sr, sc = start:start()
  if not is_before(sr, sc, br, bc) then sr, sc = br, bc end
  if not skipped then
    local before = vim.api.nvim_buf_get_text(buf, sr, 0, sr, sc, {})[1]
    sc = #before:match('^[%s})%];,]*')
  end

  local parts = {}
  for row = sr, br do
    local text = code_text(root, buf, row, row == sr and sc or 0,
      row == br and bc or -1)
    if text ~= '' then parts[#parts + 1] = text end
  end

  -- A bare block can't stand at file level: there the parser didn't know the
  -- statement (HLSL's `cbuffer Name : register(b0)`), so take the line above.
  if #parts == 0 and parent and (not parent:parent() or parent:type() == 'ERROR') then
    for row = br - 1, math.max(br - 5, 0), -1 do
      local text = code_text(root, buf, row, 0, -1)
      if text ~= '' then
        if not text:find('[;{},]$') then parts[1] = text end
        break
      end
    end
  end

  -- Odin's grammar reads `foo()` + a block on the next line as a struct literal
  -- `foo(){...}`.  In Odin that takes a '\' at the end of the line, so without
  -- one it is a bare block, unless a control statement wants its body there.
  if vim.bo[buf].filetype == 'odin' and brace:parent():type() == 'struct' and br > 0
    and code_text(root, buf, br, 0, bc) == '' then
    local above = vim.api.nvim_buf_get_lines(buf, br - 1, br, false)[1]
    local word  = (parts[1] or ''):gsub('^[%w_]+:%s*', ''):match('^#?%a+')
    if not above:find('\\%s*$') and not ODIN_CONTROL[word] then return end
  end

  local text = table.concat(parts, ' '):gsub('%s+', ' ')
  if text == '' then return end
  if #parts > 1 then  -- a parameter list that had a line per parameter
    text = text:gsub('([%(%[]) ', '%1'):gsub(',? ([%)%]])', '%1')
  end
  if vim.fn.strchars(text) > MAX_WIDTH then
    text = vim.fn.strcharpart(text, 0, MAX_WIDTH - 1) .. '…'
  end
  return text
end

-- ─── Finding the scopes around the cursor ────────────────────────────────────

-- The '{' and '}' among the children of `node` that enclose the position.
local function enclosing_braces(node, row, col)
  local open_stack = {}
  for child in node:iter_children() do
    local t = child:type()
    if t == '{' then
      open_stack[#open_stack + 1] = child
    elseif t == '}' then
      local open = table.remove(open_stack)
      local er, ec = child:end_()
      if open and is_before(row, col, er, ec) then
        local sr, sc = open:start()
        if not is_before(row, col, sr, sc) and not child:missing() then
          return open, child
        end
      end
    end
  end
end

-- Labels (row → text) of every block around the position, innermost first; if
-- several end on the same line, the outermost one wins.
local function scope_labels(buf, row, col)
  local labels = {}
  local parser = vim.treesitter.get_parser(buf, nil, { error = false })
  if not parser then return labels end
  parser:parse({ row, row + 1 })

  local range = { row, col, row, col }
  local tree  = parser:language_for_range(range):tree_for_range(range)
  local root  = tree and tree:root()
  local node  = root and root:descendant_for_range(unpack(range))
  while node do
    local open, close = enclosing_braces(node, row, col)
    if open then
      local last = close:start()
      if last - open:start() > MIN_LINES then
        labels[last] = header(root, buf, open) or labels[last]
      end
    end
    node = node:parent()
  end
  return labels
end

-- The cursor as a 0-based position.  In the indentation it counts as being on
-- the line's first character, so all of a line with just a brace is in scope.
-- In Insert mode it counts as being on the character before it, so a '}' that
-- was just typed gets its label.
local function cursor_position()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  if col > 0 and vim.api.nvim_get_mode().mode:find('^i') then col = col - 1 end
  local indent = vim.api.nvim_get_current_line():match('^%s*()%S')
  return row - 1, math.max(col, (indent or 1) - 1)
end

-- ─── Drawing ─────────────────────────────────────────────────────────────────

local labeled_buf  -- the buffer that has labels now

-- Shows the labels for the cursor in the current window and removes all others.
function M.refresh()
  if labeled_buf and vim.api.nvim_buf_is_valid(labeled_buf) then
    vim.api.nvim_buf_clear_namespace(labeled_buf, ns, 0, -1)
  end
  labeled_buf = nil

  local buf = vim.api.nvim_get_current_buf()
  if not enabled or vim.bo[buf].buftype ~= '' then return end

  -- Two windows can show the same file: label only the one with the cursor.
  vim.api.nvim__ns_set(ns, { wins = { vim.api.nvim_get_current_win() } })
  labeled_buf = buf
  for row, label in pairs(scope_labels(buf, cursor_position())) do
    vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {
      virt_text     = { { PREFIX .. label, 'BraceLabel' } },
      virt_text_pos = 'eol',
      hl_mode       = 'combine',
    })
  end
end

vim.api.nvim_create_autocmd({
  'CursorMoved', 'CursorMovedI', 'TextChanged', 'TextChangedI', 'TextChangedP',
  'InsertEnter', 'InsertLeave', 'WinEnter', 'BufEnter', 'FileType',
}, {
  group    = vim.api.nvim_create_augroup('brace_labels', { clear = true }),
  callback = function() M.refresh() end,
})

function M.toggle()
  enabled = not enabled
  M.refresh()
end

vim.api.nvim_create_user_command('BraceLabelsToggle', M.toggle,
  { desc = 'Show/hide the opening statement after closing braces' })

return M
