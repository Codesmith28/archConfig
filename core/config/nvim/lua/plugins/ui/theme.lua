return {
    {
        "catppuccin/nvim",
        name = "catppuccin",
        lazy = true,
        opts = {
            transparent_background = true,
            styles = {
                comments = { "italic" },
            },
            custom_highlights = function(colors)
                return {
                    LspInlayHint = {
                        fg = colors.surface2,
                        bg = colors.none,
                        style = { "italic" },
                    },
                    DiagnosticUnnecessary = {
                        fg = colors.surface2,
                        style = { "italic" },
                    },
                }
            end,
        },
    },
    {
        "folke/tokyonight.nvim",
        lazy = true,
        opts = {
            transparent = true,
            styles = {
                comments = { italic = true },
            },
            on_highlights = function(hl, c)
                hl.LspInlayHint = {
                    fg = c.dark3,
                    bg = c.none,
                    italic = true,
                }
                hl.DiagnosticUnnecessary = {
                    fg = c.dark3,
                    italic = true,
                }
                -- hl.DiagnosticUnderlineHint = {
                --     undercurl = false,
                -- }
            end,
        },
    },

    {
        "Codesmith28/gruvbox_v2.nvim",
        lazy = true,
        priority = 1000,
        opts = {
            transparent = "true",
            contrast = "hard",
        },
    },

    {
        "bergholmm/cursor-dark.nvim",
        -- The colorscheme hardcodes an opaque background for the editor area;
        -- no config option exists, so clear just the buffer highlights after
        -- it loads. Float/statusline/tabline backgrounds stay opaque.
        config = function()
            vim.api.nvim_create_autocmd("ColorScheme", {
                group = vim.api.nvim_create_augroup("user_cursor_dark_transparent_buffer", { clear = true }),
                pattern = "cursor-dark",
                callback = function()
                    for _, group in ipairs({ "Normal", "NormalNC", "SignColumn", "FoldColumn" }) do
                        local hl = vim.api.nvim_get_hl(0, { name = group })
                        vim.api.nvim_set_hl(0, group, vim.tbl_extend("force", hl, { bg = "none" }))
                    end
                end,
            })
        end,
    },

    {
        "f-person/auto-dark-mode.nvim",
        -- priority = 1000,
        config = function()
            require("auto-dark-mode").setup({
                update_interval = 500,
                set_dark_mode = function()
                    vim.api.nvim_set_option_value("background", "dark", {})
                    -- vim.cmd("colorscheme tokyonight-night")
                    vim.cmd.colorscheme("cursor-dark")
                end,
                set_light_mode = function()
                    vim.api.nvim_set_option_value("background", "light", {})
                    vim.cmd("colorscheme tokyonight-day")
                end,
            })
        end,
    },
}
