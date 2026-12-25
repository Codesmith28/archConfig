local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
    local lazyrepo = "https://github.com/folke/lazy.nvim.git"
    local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
    if vim.v.shell_error ~= 0 then
        vim.api.nvim_echo({
            { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
            { out, "WarningMsg" },
            { "\nPress any key to exit..." },
        }, true, {})
        vim.fn.getchar()
        os.exit(1)
    end
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
    spec = {
        -- add LazyVim and import its plugins
        { "LazyVim/LazyVim", import = "lazyvim.plugins" },
        -- import/override with your plugins
        -- NOTE: lazy.nvim's `import` only auto-discovers files directly inside
        -- the given module, or a subfolder if IT has an init.lua -- it does not
        -- recurse further. Our plugins are grouped into category subfolders, so
        -- each one is imported explicitly instead of relying on one `plugins` import.
        { import = "plugins.lsp" },
        { import = "plugins.lang" },
        { import = "plugins.ui" },
        { import = "plugins.editor" },
        { import = "plugins.tools" },
    },
    defaults = {
        -- By default, only LazyVim plugins will be lazy-loaded. Your custom plugins will load during startup.
        -- If you know what you're doing, you can set this to `true` to have all your custom plugins lazy-loaded by default.
        lazy = false,
        -- It's recommended to leave version=false for now, since a lot the plugin that support versioning,
        -- have outdated releases, which may break your Neovim install.
        version = false, -- always use the latest git commit
        -- version = "*", -- try installing the latest stable version for plugins that support semver
    },
    ui = {
        border = "rounded",
    },
    install = { colorscheme = { "ayu", "tokyonight", "habamax" } },
    -- A Ctrl-Z'd nvim has no UI attached, so lazy mistakes it for --headless and
    -- io.write()s checker logs straight onto the shared tty. Only keep that
    -- output for real `nvim --headless` runs (e.g. "+Lazy! sync").
    headless = (function()
        local real = vim.tbl_contains(vim.v.argv, "--headless")
        return { process = real, log = real, task = real, colors = real }
    end)(),
    checker = {
        enabled = true, -- check for plugin updates periodically
        notify = false, -- notify on update
    }, -- automatically check for plugin updates
    performance = {
        rtp = {
            -- disable some rtp plugins
            disabled_plugins = {
                "gzip",
                -- "matchit",
                -- "matchparen",
                -- "netrwPlugin",
                "tarPlugin",
                "tohtml",
                "tutor",
                "zipPlugin",
            },
        },
    },
})
