-- lua/lsp.lua

require('mason').setup({
    ui = {
        icons = {
            package_installed   = '✓',
            package_pending     = '➜',
            package_uninstalled = '✗',
        },
    },
})

-- Repo root: nvim.bat points XDG_CONFIG_HOME at <root>/config.
local portable_root = vim.fn.fnamemodify(vim.fn.stdpath('config'), ':h:h')

-- ─── Odin (ols) helpers ──────────────────────────────────────────────────────

local is_windows = vim.fn.has('win32') == 1

-- Path in a form two paths can be compared in (Windows paths ignore case,
-- and LSP locations may come back as c:/... while buffers say C:\...).
local function cmp_path(path)
    path = vim.fs.normalize(path)
    return is_windows and path:lower() or path
end

-- Odin's install directory: $ODIN_ROOT, else wherever odin.exe is on PATH,
-- else C:/Odin.  Found without running `odin`, so startup stays fast.
local odin_root = (function()
    local env = os.getenv('ODIN_ROOT')
    if env and env ~= '' then return vim.fs.normalize(env) end
    local exe = vim.fn.exepath('odin')
    if exe ~= '' then return vim.fs.dirname(vim.fs.normalize(exe)) end
    if vim.fn.isdirectory('C:/Odin/core') == 1 then return 'C:/Odin' end
end)()

local odin_collections = {}
if odin_root then
    for _, name in ipairs({ 'base', 'core', 'vendor', 'shared' }) do
        local dir = odin_root .. '/' .. name
        if vim.fn.isdirectory(dir) == 1 then
            table.insert(odin_collections, { name = name, path = dir })
        end
    end
end

local function in_odin_library(fname)
    local f = cmp_path(fname)
    for _, c in ipairs(odin_collections) do
        local dir = cmp_path(c.path) .. '/'
        if f:sub(1, #dir) == dir then return true end
    end
    return false
end

local function has_odin_files(dir)
    local ok, found = pcall(function()
        for name, kind in vim.fs.dir(dir) do
            if kind == 'file' and name:match('%.odin$') then return true end
        end
        return false
    end)
    return ok and found
end

-- Which ols server a buffer belongs to.  One server per project, never one
-- per package directory, which is what lspconfig's '*.odin' fallback gives
-- a folder without ols.json / .git:
--   * A file in Odin's own library (base/core/vendor/shared, usually reached
--     by goto-definition) joins the server of the buffer you came from, else
--     any running one, rather than starting a fresh, empty server for it.
--   * Otherwise the nearest folder with ols.json or .git.
--   * Otherwise the topmost folder of the unbroken chain of folders holding
--     .odin files, so a project's sub-packages share one server.
local function ols_root_dir(bufnr, on_dir)
    local fname = vim.api.nvim_buf_get_name(bufnr)
    if fname == '' then return end

    if in_odin_library(fname) then
        local alt    = vim.fn.bufnr('#')
        local from   = alt > 0 and vim.lsp.get_clients({ name = 'ols', bufnr = alt })[1]
        local all    = vim.lsp.get_clients({ name = 'ols' })
        local client = from or all[#all]
        if client and client.root_dir then
            on_dir(client.root_dir)
            return
        end
    end

    local root = vim.fs.root(fname, { 'ols.json', '.git' })
    if not root then
        local dir = vim.fs.dirname(vim.fs.normalize(fname))
        root = dir
        while true do
            local parent = vim.fs.dirname(dir)
            if not parent or parent == dir or not has_odin_files(parent) then break end
            dir, root = parent, parent
        end
    end
    on_dir(root)
end

-- Restart ols when it dies on its own (a panic in the server).  A normal
-- shutdown exits 0, and a stop from Neovim (:LspRestart, quitting) comes
-- with a signal; those are left alone.  Gives up after 3 crashes in a
-- minute so a server that dies on startup doesn't loop.
local ols_crashes = {}
local function ols_on_exit(code, signal, client_id)
    if code == 0 or signal ~= 0 then return end
    -- Read the dead client now: Neovim empties it on the next tick.
    local dead = vim.lsp.get_client_by_id(client_id)
    if not dead then return end
    local root = dead.root_dir
    local bufs = vim.tbl_keys(dead.attached_buffers)
    vim.schedule(function()
        if vim.v.exiting ~= vim.NIL then return end
        local now = vim.uv.now()
        ols_crashes = vim.tbl_filter(function(t) return now - t < 60000 end, ols_crashes)
        if #ols_crashes >= 3 then
            vim.notify('ols keeps crashing; not restarting it again.  '
                .. ':LspRestart ols to retry.', vim.log.levels.ERROR)
            return
        end
        table.insert(ols_crashes, now)
        vim.notify(('ols crashed (exit code %d); restarting it.'):format(code),
                   vim.log.levels.WARN)
        -- Let Neovim drop the dead client first, then start one server on
        -- the same root and give it the same buffers (the first start
        -- creates it, the rest reuse it).
        vim.defer_fn(function()
            local config    = vim.deepcopy(vim.lsp.config.ols)
            config.root_dir = root
            for _, b in ipairs(bufs) do
                if vim.api.nvim_buf_is_loaded(b) then
                    vim.lsp.start(config, { bufnr = b })
                end
            end
        end, 500)
    end)
end

local servers = {
    ts_ls         = {},
    eslint        = {},
    cssls         = {},
    html          = {},
    pyright       = {},
    clangd        = {},
    gopls         = {},
    ols           = {
        -- Local OLS build (see CLAUDE.md) instead of Mason's: built from
        -- OLS master against the installed Odin, so its parser matches the
        -- compiler's syntax (Mason's nightly panicked on newer core code),
        -- plus ols/build-tags-fix.patch: upstream ORs separate `#+build`
        -- lines instead of ANDing them, so files like core:time's
        -- time_other.odin get indexed on Windows and shadow the
        -- _windows.odin definitions, and ols/when-package-defines.patch:
        -- `when pkg.NAME` is evaluated from the defines in ols.json.
        cmd      = { portable_root .. '/ols/ols.exe' },
        root_dir = ols_root_dir,
        on_exit  = ols_on_exit,
        -- Formatting style is not set here: OLS reads it only from the
        -- nearest odinfmt.json above the file (template: ols/odinfmt.json).
        init_options = {
            collections = odin_collections,
        },
    },
    lua_ls        = {
        settings = {
            Lua = {
                runtime     = { version = 'LuaJIT' },
                workspace   = {
                    checkThirdParty = false,
                    library = vim.api.nvim_get_runtime_file('', true),
                },
                diagnostics = { globals = { 'vim' } },
                telemetry   = { enable = false },
            },
        },
    },
}

local capabilities = vim.lsp.protocol.make_client_capabilities()
local ok_cmp, cmp_lsp = pcall(require, 'cmp_nvim_lsp')
if ok_cmp then
    capabilities = cmp_lsp.default_capabilities(capabilities)
end

local function on_attach(client, bufnr)
    local function map(lhs, rhs, desc)
        vim.keymap.set('n', lhs, rhs,
            { noremap = true, silent = true, buffer = bufnr, desc = desc })
    end

    map('gd',         vim.lsp.buf.definition,      'Goto definition')
    map('gD',         vim.lsp.buf.declaration,     'Goto declaration')
    map('gi',         vim.lsp.buf.implementation,  'Goto implementation')
    map('gr',         vim.lsp.buf.references,      'Find references')
    map('gt',         vim.lsp.buf.type_definition, 'Goto type definition')
    map('<C-p>',      vim.lsp.buf.signature_help,  'Signature help')
    map('<leader>ca', vim.lsp.buf.code_action,     'Code action')
    map('[d',         vim.diagnostic.goto_prev,    'Previous diagnostic')
    map(']d',         vim.diagnostic.goto_next,    'Next diagnostic')

    if client.supports_method('textDocument/formatting') then
        map('<leader>f', function()
            vim.lsp.buf.format({ async = true })
        end, 'Format buffer')
    end

    -- Show the active parameter list in a floating window as you type
    -- (no virtual text hint, to match the no-inline-clutter diagnostic style).
    require('lsp_signature').on_attach({
        bind             = true,
        hint_enable      = false,
        floating_window  = true,
        close_timeout    = 4000,
        max_height       = 8,
        max_width        = 60,
        handler_opts     = { border = 'rounded' },
    }, bufnr)
end

require('mason-lspconfig').setup({
    ensure_installed = vim.tbl_keys(servers),
})

-- Set up every server directly with vim.lsp.config()/vim.lsp.enable()
-- (the require('lspconfig')[name].setup() "framework" is deprecated on
-- Nvim 0.11+ and, on top of that, did not reliably call on_attach for
-- every installed server here, e.g. ols) — this guarantees on_attach
-- always runs for every server.
for server_name, server_config in pairs(servers) do
    local config        = vim.deepcopy(server_config)
    config.on_attach    = on_attach
    config.capabilities = capabilities
    vim.lsp.config(server_name, config)
    vim.lsp.enable(server_name)
end

-- ─── Diagnostic display ──────────────────────────────────────────────────────
--
-- No virtual text (the inline messages at end of line that go off-screen).
-- No gutter signs.
-- Coloured underlines: yellow for warnings, red for errors.  Lines holding
-- an error also get a full-width background (DiagnosticErrorLine).
-- Full message shown in a float when you press <C-m> (see keymaps.lua).

local function define_diagnostic_highlights()
    vim.api.nvim_set_hl(0, 'DiagnosticErrorLine', { bg = '#3b1a1d' })
end
define_diagnostic_highlights()
-- `:colorscheme` runs `hi clear`, which would wipe the group.
vim.api.nvim_create_autocmd('ColorScheme', { callback = define_diagnostic_highlights })

-- The built-in `signs` handler can do this with `linehl`, but it also places
-- a sign, which opens the sign column.  This handler sets only the line
-- highlight.  Only the line an error starts on is painted (the underline
-- still covers the whole span), so a multi-line error doesn't flood a block.
--
-- Each diagnostic source (one per LSP client) gets its own extmark namespace,
-- so ts_ls re-publishing doesn't clear eslint's error lines.
local function error_line_ns(namespace)
    local ns = vim.diagnostic.get_namespace(namespace)
    if not ns.user_data.error_line_ns then
        ns.user_data.error_line_ns =
            vim.api.nvim_create_namespace('diagnostic_error_line_' .. ns.name)
    end
    return ns.user_data.error_line_ns
end

vim.diagnostic.handlers.error_line = {
    show = function(namespace, bufnr, diagnostics, _)
        -- Servers publish diagnostics for files that aren't open; those get
        -- unloaded buffers whose line count is 0, so there's nothing to paint
        -- (the built-in handlers skip them too).
        if not vim.api.nvim_buf_is_loaded(bufnr) then
            return
        end
        local ns         = error_line_ns(namespace)
        local last_line  = vim.api.nvim_buf_line_count(bufnr) - 1
        vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
        for _, d in ipairs(diagnostics) do
            if d.severity == vim.diagnostic.severity.ERROR then
                vim.api.nvim_buf_set_extmark(bufnr, ns,
                    math.max(0, math.min(d.lnum, last_line)), 0, {
                        line_hl_group = 'DiagnosticErrorLine',
                        priority      = vim.hl.priorities.diagnostics,
                    })
            end
        end
    end,
    hide = function(namespace, bufnr)
        if vim.api.nvim_buf_is_valid(bufnr) then
            vim.api.nvim_buf_clear_namespace(bufnr, error_line_ns(namespace), 0, -1)
        end
    end,
}

vim.diagnostic.config({
    error_line       = true,    -- full-line background on error lines
    virtual_text     = false,   -- disable end-of-line inline messages
    signs            = false,   -- disable gutter W / E symbols
    underline        = true,    -- coloured underline at the problem site
    update_in_insert = false,
    severity_sort    = true,
    float = {
        border = 'rounded',
        source = 'always',
        header = '',
        prefix = '',
    },
})
