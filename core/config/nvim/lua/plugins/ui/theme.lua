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

    -- {
    --     "Codesmith28/gruvbox_v2.nvim",
    --     dir = "~/personal/Projects/gruvbox_v2.nvim", -- <--- test local repo
    --     lazy = false,
    --     priority = 1000,
    --     opts = {
    --         contrast = "hard",
    --         transparent = "true"
    --     },
    -- },
    -- lua/plugins/rose-pine.lua

    {
        "f-person/auto-dark-mode.nvim",
        -- priority = 1000,
        config = function()
            require("auto-dark-mode").setup({
                update_interval = 500,
                set_dark_mode = function()
                    vim.api.nvim_set_option_value("background", "dark", {})
                    vim.cmd("colorscheme tokyonight-night")
                end,
                set_light_mode = function()
                    vim.api.nvim_set_option_value("background", "light", {})
                    vim.cmd("colorscheme tokyonight-day")
                end,
            })
        end,
    },
}
