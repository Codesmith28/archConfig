-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local map = vim.keymap.set

-- Escape in insert mode
map("i", "kj", "<Esc>", { desc = "Escape insert mode" })

-- Select all / Copy all
map("n", "<C-a>", "ggVG", { desc = "Select all" })
map("n", "<C-c>", 'mzggVG"+y`z', { desc = "Copy all to clipboard" })

-- Fast, non-blocking save that can be spammed without delay
-- Skips formatting and disk writes if buffer is unmodified; prevents prompt freezes across multiple nvim instances
local function fast_save()
    local buf = vim.api.nvim_get_current_buf()
    local name = vim.api.nvim_buf_get_name(buf)

    -- If buffer is not modified and already exists on disk, nothing to write
    if not vim.bo[buf].modified and name ~= "" then
        pcall(vim.cmd, "checktime")
        return
    end

    -- If file has a name, write with 'silent! write!' to prevent modal conflict prompts if modified externally
    if name ~= "" then
        vim.cmd("silent! write!")
    else
        vim.cmd("write")
    end
end

map({ "n", "v", "x", "s" }, "<C-s>", function()
    fast_save()
    if vim.fn.mode() ~= "n" then
        vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "n", false)
    end
end, { desc = "Save File (Fast & Safe)" })

map("i", "<C-s>", function()
    fast_save()
    vim.cmd("stopinsert")
end, { desc = "Save File (Fast & Safe)" })

-- Harpoon 2 mappings are managed in lua/plugins/editor/harpoon.lua (<leader>ha, <leader>hh, <leader>h1-h4)

-- Move lines in visual mode
map("v", "<C-j>", ":m '>+1<CR>gv=gv", { silent = true, desc = "Move line down" })
map("v", "<C-k>", ":m '<-2<CR>gv=gv", { silent = true, desc = "Move line up" })

-- Duplicate lines
map("n", "<A-S-Down>", "<cmd>t.<CR>", { desc = "Duplicate line down" })
map("n", "<A-S-Up>", "<cmd>t.-1<CR>", { desc = "Duplicate line up" })
map("i", "<A-S-Down>", "<cmd>t.<CR>", { desc = "Duplicate line down" })
map("i", "<A-S-Up>", "<cmd>t.-1<CR>", { desc = "Duplicate line up" })
map("v", "<A-S-Down>", ":t '> <CR>gv", { silent = true, desc = "Duplicate selection down" })
map("v", "<A-S-Up>", ":t '<-1 <CR>gv", { silent = true, desc = "Duplicate selection up" })

-- Add go tags (only if go is available):
if require("config.deps").has_go then
    map("n", "<leader>gsj", "<cmd>GoTagAdd json<CR>", { desc = "Add json struct tags" })
    map("n", "<leader>gsy", "<cmd>GoTagAdd yaml<CR>", { desc = "Add yaml struct tags" })
end

-- Format only git-modified lines (Works for both Conform formatters & LSP)
local function format_modified_lines()
    local gs = package.loaded.gitsigns
    if not gs then
        vim.notify("Gitsigns not loaded", vim.log.levels.WARN)
        return
    end

    local hunks = gs.get_hunks()
    if not hunks or vim.tbl_isempty(hunks) then
        vim.notify("No modified lines found to format", vim.log.levels.INFO)
        return
    end

    local conform = require("conform")

    -- Loop bottom-up (reverse order) so line-number shifts from formatting
    -- do not break the calculated positions of earlier hunks higher up.
    for i = #hunks, 1, -1 do
        local hunk = hunks[i]
        if hunk.type ~= "delete" and hunk.added.count > 0 then
            local start_line = hunk.added.start
            local end_line = hunk.added.start + hunk.added.count - 1

            conform.format({
                async = false, -- Crucial: Blocks execution so line positions update sequentially
                range = {
                    ["start"] = { start_line, 0 },
                    ["end"] = { end_line, 0 },
                },
            })
        end
    end
    vim.notify("Formatted modified lines", vim.log.levels.INFO)
end

-- format modified lines only
vim.keymap.set("n", "<leader>mf", format_modified_lines, { desc = "Format modified lines" })

-- Neovim 0.13+ built-in multicursor: LazyVim maps <C-l> to <C-w>l (right window),
-- shadowing Neovim's default <C-L> multicursor clear. Keep <C-l> for windows and
-- expose multicursor clearing on <leader>Q as well as LazyVim's <leader>ur redraw map.
if vim.fn.has("nvim-0.13") == 1 then
    local mc_ns = vim.api.nvim_create_namespace("nvim.multicursor")

    map("n", "<leader>Q", function()
        vim.api.nvim_buf_clear_namespace(0, mc_ns, 0, -1)
    end, { desc = "Clear Multicursors" })

    map(
        "n",
        "<leader>ur",
        "<Cmd>nohlsearch<Bar>diffupdate"
            .. '<Bar>call nvim_buf_clear_namespace(0, nvim_create_namespace("nvim.multicursor"), 0, -1)'
            .. "<Bar>normal! <C-L><CR>",
        { desc = "Redraw / Clear hlsearch / Diff Update / Clear Multicursors" }
    )
end
