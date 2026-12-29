-- lua/plugins.lua

return {

    -- ─── Colorscheme ───────────────────────────────────────────────────────────
    {
        "rafamadriz/gruvbox",
        lazy = false,
        priority = 1000,
        config = function()
            -- vim.cmd('colorscheme gruvbox')
        end,
    },
    {
        "alljokecake/naysayer-theme.nvim",
        lazy = false,
        config = function()
            require('naysayer').setup({
                variant = 'main',
                dark_variant = 'main',
                bold_vert_split = false,
                dim_nc_background = false,
                disable_background = true,
                disable_float_background = true,
                disable_italics = true,
                -- Neovide draws a highlight's `blend` as real see-through
                -- pixels (the desktop shows through diff lines, MatchParen,
                -- ...).  The theme already mixes `blend` into `bg` before
                -- setting the group, so do that mixing here and drop the
                -- attribute: same colour, fully opaque.
                before_highlight = function(group, hl, palette)
                    -- Pop-ups (Ctrl+M, signature help, completion) get a
                    -- lighter shade of the editor's #031c1f so they stand
                    -- out.  Set here because `disable_float_background`
                    -- overwrites a NormalFloat in `highlight_groups`.
                    if group == 'NormalFloat' then
                        hl.bg = '#0f3a40'
                    elseif group == 'FloatBorder' then
                        hl.fg, hl.bg = '#82aaa3', '#0f3a40'
                    elseif group == 'LspSignatureActiveParameter' then
                        hl.bg = '#1f5c64'
                    end
                    if hl.blend and hl.bg and hl.blend >= 0 and hl.blend <= 100 then
                        hl.bg = require('naysayer.utilities').blend(
                            hl.bg, hl.blend_on or palette.base, hl.blend / 100)
                        hl.blend = nil
                    end
                end,
            })
            vim.cmd('colorscheme naysayer')
        end,
    },

    -- ─── Brace Highlights ──────────────────────────────────────────────────────
    {
        "lukas-reineke/indent-blankline.nvim",
        main = "ibl",
        ---@module "ibl"
        ---@type ibl.config
        opts = {
            -- ibl's built-in Odin scopes cover only code blocks; add type
            -- bodies (named and inline), struct literals and switches so
            -- their braces get a scope line too.
            scope = {
                include = {
                    node_type = {
                        odin = {
                            'struct_declaration', 'enum_declaration',
                            'union_declaration', 'bit_field_declaration',
                            'struct_type', 'enum_type', 'union_type', 'bit_field_type',
                            'struct', 'switch_statement',
                        },
                    },
                },
            },
        },
    },

    -- ─── Reference highlighting ────────────────────────────────────────────────
    -- Highlights other uses of the word under the cursor (LSP → treesitter →
    -- regex).  Shift+J / Shift+K jump between them; see keymaps.lua.
    {
        'RRethy/vim-illuminate',
        lazy   = false,
        config = function()
            require('illuminate').configure({
                providers = { 'lsp', 'treesitter', 'regex' },
                delay     = 100,
            })
        end,
    },

    -- ─── Telescope ─────────────────────────────────────────────────────────────
    {
        'nvim-telescope/telescope.nvim',
        event        = 'VimEnter',
        dependencies = {
            'nvim-lua/plenary.nvim',
            'nvim-telescope/telescope-file-browser.nvim',
        },
        config = function()
            local actions = require('telescope.actions')

            require('telescope').setup({
                defaults = {
                    mappings = {
                        i = {
                            ['<Esc>'] = actions.close,
                            ['<C-g>'] = actions.close,
                            -- <C-[> and <Esc> are the same byte (0x1B) in most terminals,
                            -- but some terminal emulators (e.g. kitty, wezterm with full
                            -- keyboard protocol) distinguish them.  Map both to be safe.
                            ['<C-[>'] = actions.close,
                            ['<C-c>'] = actions.close,
                        },
                        n = {
                            ['<Esc>'] = actions.close,
                            ['<C-g>'] = actions.close,
                            ['<C-[>'] = actions.close,
                        },
                    },
                    file_ignore_patterns = {
                        'node_modules/',
                        '%.git/',
                        '%.lock$',
                        '__pycache__/',
                        '%.pyc$',
                    },
                },
            })

            require('telescope').load_extension('file_browser')
        end,
    },

    -- ─── Comment toggling ──────────────────────────────────────────────────────
    {
        'numToStr/Comment.nvim',
        lazy   = false,
        config = function()
            require('Comment').setup({ mappings = { basic = false, extra = false } })
            -- Comment.nvim has no HLSL entry and Neovim ships no HLSL ftplugin
            -- (so 'commentstring' is empty): use C++-style comments.
            require('Comment.ft').set('hlsl', { '//%s', '/*%s*/' })
        end,
    },

    -- ─── Treesitter ────────────────────────────────────────────────────────────
    {
        'nvim-treesitter/nvim-treesitter',
        branch = 'master',
        build  = ':TSUpdate',
        lazy   = false,
        config = function()
            require('nvim-treesitter.configs').setup({
                ensure_installed = {
                    'lua', 'javascript', 'c', 'html', 'css', 'scss', 'typescript', 'svelte',
                    'odin', 'hlsl', 'cpp',
                },
                highlight = { enable = true, additional_vim_regex_highlighting = false },
                indent    = { enable = true },
            })
        end,
    },

    -- ─── LSP stack ─────────────────────────────────────────────────────────────
    { 'williamboman/mason.nvim' },
    { 'williamboman/mason-lspconfig.nvim' },
    { 'neovim/nvim-lspconfig' },
    { 'ray-x/lsp_signature.nvim' },

    -- ─── Completion ────────────────────────────────────────────────────────────
    { 'hrsh7th/nvim-cmp' },
    { 'hrsh7th/cmp-nvim-lsp' },

    -- ─── Claude Code ───────────────────────────────────────────────────────────
    -- IDE bridge for the Claude Code CLI (MCP server, selection tracking,
    -- diffs).  No snacks.nvim: the terminal is our own panel
    -- (lua/claude_panel.lua), passed in as a custom provider.  Keys live in
    -- windows.lua.
    {
        'coder/claudecode.nvim',
        event  = 'VeryLazy',
        config = function()
            require('claudecode').setup({
                log_level        = 'warn',
                focus_after_send = true,   -- Alt+C (visual) / \ab land in Claude
                terminal = {
                    provider               = require('claude_panel').provider,
                    split_width_percentage = 0.30,
                },
                -- Inline diff: one read-only view, removed and added lines
                -- interleaved.  With 2+ editors open it borrows one of them
                -- (claude_panel.lua), otherwise it opens beside the editor.
                -- The default side-by-side diff adds two panels (before +
                -- after) whenever that editor shows a different file.
                diff_opts = { layout = 'unified' },
            })
        end,
    },
}
