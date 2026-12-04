-- Autocmds are automatically loaded on the VeryLazy event
-- (Helm filetype detection lives in ftdetect/helm.lua instead -- it needs to
-- run at startup, before VeryLazy fires.)

-- ============================================================================
-- Auto-reload buffers changed on disk (agents, formatters, git, other editors)
--
-- 'autoread' alone only decides what :checktime does once triggered. External
-- agents often write while Neovim keeps focus (or inside multiplexers/UIs
-- without focus events) and across symlinked paths or non-file splits.
--
-- Strategy:
--   1. libuv fs events watch buffer directories (and symlink targets).
--   2. Targeted per-buffer :checktime <bufnr> checks real file buffers
--      (visible or hidden) even when focus is in a nofile/terminal split.
--   3. Safe BufNewFile tracking loads newly created files (including 0-byte)
--      without triggering Neovim's blocking W13 prompt.
--   4. A 2s unref'd timer + focus/idle/terminal autocmds act as fallbacks.
-- ============================================================================

local uv = vim.uv or vim.loop

-- Supersede LazyVim's bare :checktime autocmds so FocusGained/TermLeave cannot
-- race ahead of load_appeared_files() and trigger W13, and so nofile splits do
-- not suppress visible file reloads.
vim.api.nvim_create_augroup("lazyvim_checktime", { clear = true })
local user_checktime_group = vim.api.nvim_create_augroup("user_checktime", { clear = true })

--- Check whether a buffer is a loaded, real local-file buffer.
---@param buf integer
---@return boolean, string?
local function is_real_file_buf(buf)
    if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
        return false, nil
    end
    if vim.bo[buf].buftype ~= "" then
        return false, nil
    end
    local name = vim.api.nvim_buf_get_name(buf)
    if name == "" or (name:sub(1, 1) ~= "/" and not name:match("^%a:[/\\]")) then
        return false, nil
    end
    return true, name
end

---@param buf integer
---@return boolean
local function is_empty_buf(buf)
    return vim.api.nvim_buf_line_count(buf) == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
end

--- Polling is unsafe in command-line, prompt, shell, or operator-pending modes,
--- or inside a command-line window (E11).
---@return boolean
local function can_poll()
    if vim.fn.getcmdwintype() ~= "" then
        return false
    end
    local mode = vim.fn.mode(1)
    local prefix = mode:sub(1, 1)
    return prefix ~= "c" and prefix ~= "r" and prefix ~= "!" and mode:sub(1, 2) ~= "no"
end

---@param buf integer
local function clear_buffer_change_state(buf)
    if not vim.api.nvim_buf_is_valid(buf) then
        return
    end
    vim.b[buf].user_awaiting_creation = nil
    vim.b[buf].user_fcs_conflict_state = nil
    vim.b[buf].user_fcs_deleted_state = nil
end

---@param buf integer
local function mark_if_awaiting_creation(buf)
    local ok, name = is_real_file_buf(buf)
    if not ok or not name or vim.bo[buf].modified or not is_empty_buf(buf) then
        return
    end
    if not uv.fs_stat(name) then
        vim.b[buf].user_awaiting_creation = true
    end
end

---@param buf integer
---@param name string
---@return string?
local function canonicalize_appeared_buf_name(buf, name)
    local parent = vim.fn.fnamemodify(name, ":p:h")
    local real_parent = uv.fs_realpath(parent)
    if not real_parent or real_parent == "" then
        return name
    end
    local canonical = vim.fs.joinpath(real_parent, vim.fs.basename(name))
    if canonical == name then
        return name
    end
    local existing = vim.fn.bufnr(canonical)
    if existing ~= -1 and existing ~= buf then
        return nil
    end
    if pcall(vim.api.nvim_buf_set_name, buf, canonical) then
        return canonical
    end
    return nil
end

--- Load a newly opened, still-empty buffer as soon as its file is created on
--- disk (including 0-byte files), avoiding Neovim's blocking W13 prompt.
local function load_appeared_files()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        local ok, name = is_real_file_buf(buf)
        if ok and name and vim.b[buf].user_awaiting_creation and not vim.bo[buf].modified and is_empty_buf(buf) then
            local stat = uv.fs_stat(name)
            if stat and stat.type == "file" then
                -- Canonicalize parent symlinks (e.g. /tmp -> /private/tmp on macOS)
                -- before :edit so Neovim reloads in-place instead of allocating a
                -- duplicate buffer and leaving the original open for W13.
                local target_name = canonicalize_appeared_buf_name(buf, name)
                if target_name then
                    vim.b[buf].user_awaiting_creation = nil
                    local loaded = pcall(vim.api.nvim_buf_call, buf, function()
                        vim.cmd("silent! keepalt edit")
                    end)
                    if loaded then
                        local filename = vim.fn.fnamemodify(target_name, ":t")
                        vim.schedule(function()
                            vim.notify(
                                string.format("File '%s' appeared on disk. Buffer loaded!", filename),
                                vim.log.levels.INFO,
                                { title = "File Loaded" }
                            )
                        end)
                    end
                end
            end
        end
    end
end

--- Run :checktime per real-file buffer so both visible splits (even while
--- focus is in a nofile/terminal window) and hidden buffers reload safely.
local function checktime_buffers()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        local ok = is_real_file_buf(buf)
        if ok and not vim.b[buf].user_awaiting_creation then
            pcall(vim.cmd, "silent! checktime " .. buf)
        end
    end
end

local polling = false

local function poll()
    if vim.v.exiting ~= vim.NIL or polling then
        return
    end
    polling = true
    local ok, err = pcall(function()
        local can_ok, allowed = pcall(can_poll)
        if not can_ok or not allowed then
            return
        end
        load_appeared_files()
        checktime_buffers()
    end)
    polling = false
    if not ok and err then
        vim.schedule(function()
            vim.notify(tostring(err), vim.log.levels.DEBUG, { title = "Auto-reload" })
        end)
    end
end

-- --- Filesystem watchers ----------------------------------------------------

local watches = {} -- directory -> uv_fs_event handle
local checktime_queued = false

--- Coalesce bursts of fs events (git checkout, formatters, agents editing
--- several files) into a single poll.
local function queue_checktime()
    if checktime_queued then
        return
    end
    checktime_queued = true
    vim.schedule(function()
        checktime_queued = false
        poll()
    end)
end

local function stop_watch(dir)
    local handle = watches[dir]
    if not handle then
        return
    end
    watches[dir] = nil
    pcall(handle.stop, handle)
    if not handle:is_closing() then
        pcall(handle.close, handle)
    end
end

local function add_watch_dir(dirs, dir)
    if not dir or dir == "" then
        return
    end
    dirs[dir] = true
    local real_dir = uv.fs_realpath(dir)
    if real_dir and real_dir ~= "" then
        dirs[real_dir] = true
    end
end

--- Directories (and symlink targets) of all loaded, local-file buffers.
local function buffer_dirs()
    local dirs = {}
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        local ok, name = is_real_file_buf(buf)
        if ok and name then
            add_watch_dir(dirs, vim.fn.fnamemodify(name, ":p:h"))
            local real_file = uv.fs_realpath(name)
            if real_file and real_file ~= "" then
                add_watch_dir(dirs, vim.fn.fnamemodify(real_file, ":p:h"))
            end
        end
    end
    return dirs
end

local function refresh_watches()
    if vim.v.exiting ~= vim.NIL then
        return
    end
    local wanted = buffer_dirs()

    for dir in pairs(watches) do
        if not wanted[dir] then
            stop_watch(dir)
        end
    end

    for dir in pairs(wanted) do
        if not watches[dir] then
            local stat = uv.fs_stat(dir)
            if stat and stat.type == "directory" then
                local handle = uv.new_fs_event()
                local started = handle
                    and pcall(handle.start, handle, dir, {}, function(err)
                        if err then
                            vim.schedule(function()
                                if watches[dir] == handle then
                                    stop_watch(dir)
                                end
                            end)
                        else
                            queue_checktime()
                        end
                    end)
                if started then
                    watches[dir] = handle
                elseif handle and not handle:is_closing() then
                    pcall(handle.close, handle)
                end
            end
        end
    end
end

-- Slow polling fallback: catches changes the watchers cannot report (network
-- mounts, watcher limits, newly created parent dirs) across all safe modes.
local poll_timer = uv.new_timer()
if poll_timer then
    poll_timer:start(2000, 2000, queue_checktime)
    poll_timer:unref()
end

-- Cheap extra triggers: focus, terminal exit/leave, window/buffer switches,
-- idle, and leaving insert mode catch missed events immediately (scheduled to
-- run outside autocmd context so FileChangedShellPost always fires).
vim.api.nvim_create_autocmd(
    { "FocusGained", "TermClose", "TermLeave", "BufEnter", "WinEnter", "CursorHold", "InsertLeave" },
    {
        group = user_checktime_group,
        callback = queue_checktime,
    }
)

vim.api.nvim_create_autocmd("BufNewFile", {
    group = user_checktime_group,
    callback = function(args)
        if vim.api.nvim_buf_is_valid(args.buf) and vim.bo[args.buf].buftype == "" then
            local name = vim.api.nvim_buf_get_name(args.buf)
            if name ~= "" and (name:sub(1, 1) == "/" or name:match("^%a:[/\\]")) then
                vim.b[args.buf].user_awaiting_creation = true
            end
        end
    end,
})

vim.api.nvim_create_autocmd("BufFilePost", {
    group = user_checktime_group,
    callback = function(args)
        clear_buffer_change_state(args.buf)
        mark_if_awaiting_creation(args.buf)
    end,
})

vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
    group = user_checktime_group,
    callback = function(args)
        clear_buffer_change_state(args.buf)
    end,
})

-- Rebuild the watcher set whenever the set of open files changes.
vim.api.nvim_create_autocmd(
    { "VimEnter", "BufReadPost", "BufWritePost", "BufNewFile", "BufFilePost", "BufDelete", "BufUnload", "BufWipeout" },
    {
        group = user_checktime_group,
        callback = function()
            vim.schedule(refresh_watches)
        end,
    }
)

vim.api.nvim_create_autocmd("VimLeavePre", {
    group = user_checktime_group,
    callback = function()
        if poll_timer then
            pcall(poll_timer.stop, poll_timer)
            if not poll_timer:is_closing() then
                pcall(poll_timer.close, poll_timer)
            end
            poll_timer = nil
        end
        for dir in pairs(watches) do
            stop_watch(dir)
        end
    end,
})

for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    mark_if_awaiting_creation(buf)
end
vim.schedule(refresh_watches)

-- --- Reload policy ----------------------------------------------------------

--- Identify the on-disk state so repeated polls of an out-of-sync buffer stay
--- silent instead of notifying every couple of seconds.
local function new_disk_state(args, key)
    local stat = uv.fs_stat(args.file)
    local stamp = stat and string.format("%d:%d:%d", stat.mtime.sec, stat.mtime.nsec or 0, stat.size) or "missing"
    local vars = vim.b[args.buf]
    if vars[key] == stamp then
        return false
    end
    vars[key] = stamp
    return true
end

-- Safe external file change handler:
-- Automatically reloads if buffer is NOT modified locally.
-- If buffer HAS unsaved local modifications, suppresses blocking modal dialogs (W11/W12)
-- to prevent UI freeze and keeps local edits while notifying non-intrusively.
vim.api.nvim_create_autocmd("FileChangedShell", {
    group = user_checktime_group,
    callback = function(args)
        local reason = vim.v.fcs_reason
        if reason == "changed" or reason == "time" or reason == "mode" then
            vim.v.fcs_choice = "reload"
        elseif reason == "conflict" then
            vim.v.fcs_choice = ""
            if new_disk_state(args, "user_fcs_conflict_state") then
                local filename = vim.fn.fnamemodify(args.file or "", ":t")
                local message = string.format(
                    "File '%s' changed externally on disk. Retaining unsaved local buffer edits.",
                    filename
                )
                vim.schedule(function()
                    vim.notify(message, vim.log.levels.WARN, { title = "File Conflict" })
                end)
            end
        elseif reason == "deleted" then
            -- Keep the buffer as-is (agents often delete and recreate a file)
            -- and reload it once it reappears.
            vim.v.fcs_choice = ""
            if new_disk_state(args, "user_fcs_deleted_state") then
                local filename = vim.fn.fnamemodify(args.file or "", ":t")
                local message = string.format(
                    "File '%s' was deleted on disk. Buffer kept; it reloads if the file reappears.",
                    filename
                )
                vim.schedule(function()
                    vim.notify(message, vim.log.levels.WARN, { title = "File Deleted" })
                end)
            end
        end
    end,
})

local reloaded_bufs = {}
local reloaded_order = {}
local reload_notify_queued = false

local function flush_reload_notifications()
    reload_notify_queued = false
    if #reloaded_order == 0 then
        return
    end
    local items = reloaded_order
    reloaded_order = {}
    reloaded_bufs = {}

    if #items == 1 then
        vim.notify(
            string.format("File '%s' changed on disk. Buffer reloaded!", items[1]),
            vim.log.levels.INFO,
            { title = "File Reloaded" }
        )
        return
    end

    local preview = {}
    for i = 1, math.min(#items, 3) do
        table.insert(preview, items[i])
    end
    local suffix = #items > 3 and ", ..." or ""
    vim.notify(
        string.format("Reloaded %d files changed on disk (%s%s).", #items, table.concat(preview, ", "), suffix),
        vim.log.levels.INFO,
        { title = "Files Reloaded" }
    )
end

-- Coalesced notification when one or more files reload from disk
vim.api.nvim_create_autocmd("FileChangedShellPost", {
    group = user_checktime_group,
    callback = function(args)
        if vim.api.nvim_buf_is_valid(args.buf) then
            clear_buffer_change_state(args.buf)
        end
        if not reloaded_bufs[args.buf] then
            local filename = vim.fn.fnamemodify(args.file or "", ":t")
            reloaded_bufs[args.buf] = true
            table.insert(reloaded_order, filename ~= "" and filename or string.format("buf %d", args.buf))
        end
        if not reload_notify_queued then
            reload_notify_queued = true
            vim.schedule(flush_reload_notifications)
        end
    end,
})

-- Optimize format-on-save: skip formatting if buffer is unmodified
-- (prevents UI freeze and slowdowns when repeatedly saving or spamming save commands)
if LazyVim and LazyVim.format then
    local orig_format = LazyVim.format.format
    LazyVim.format.format = function(opts)
        opts = opts or {}
        local buf = opts.buf or vim.api.nvim_get_current_buf()
        if not opts.force and not vim.bo[buf].modified then
            return
        end
        return orig_format(opts)
    end
end

-- Ensure unused code/variables (DiagnosticUnnecessary) remain dimmed and italic across any colorscheme
local user_unnecessary_group = vim.api.nvim_create_augroup("user_diagnostic_unnecessary", { clear = true })
vim.api.nvim_create_autocmd({ "ColorScheme", "VimEnter" }, {
    group = user_unnecessary_group,
    callback = function()
        local hl = vim.api.nvim_get_hl(0, { name = "DiagnosticUnnecessary" })
        if hl and not hl.italic then
            vim.api.nvim_set_hl(0, "DiagnosticUnnecessary", vim.tbl_extend("force", hl, { italic = true }))
        end
    end,
})
