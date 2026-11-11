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

local servers = {
    ts_ls         = {},
    eslint        = {},
    cssls         = {},
    html          = {},
    pyright       = {},
    clangd        = {},
    gopls         = {},
    ols           = {
        -- Patched OLS build (ols/build-tags-fix.patch) instead of Mason's:
        -- upstream ORs separate `#+build` lines instead of ANDing them, so
        -- files like core:time's time_other.odin (`#+build !linux`,
        -- `#+build !windows`, ...) get indexed on Windows and shadow the
        -- _windows.odin definitions.  Remove `cmd` once upstream is fixed.
        cmd = { portable_root .. '/ols/ols.exe' },
        init_options = {
            collections = {
                { name = "core",   path = "C:\\Odin\\core" },
                { name = "vendor", path = "C:\\Odin\\vendor" },
                { name = "base",   path = "C:\\Odin\\base" },
            },
            formatter_type = "indent_tabs",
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
