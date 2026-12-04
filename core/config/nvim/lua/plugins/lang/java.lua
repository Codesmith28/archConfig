local deps = require("config.deps")

local BUILD_FILES = { "pom.xml", "build.gradle", "build.gradle.kts" }

--- Strip every LSP server capability except inlay hints (and text sync/encoding needed to compute them).
local function strip_to_inlay_hints_only(client)
    local caps = client.server_capabilities or {}
    client.server_capabilities = {
        positionEncoding = caps.positionEncoding,
        textDocumentSync = caps.textDocumentSync,
        inlayHintProvider = caps.inlayHintProvider,
    }
end

local function resolve_jdtls_bin()
    local bin = vim.fn.exepath("jdtls")
    if bin ~= "" then
        return bin
    end
    local mason_bin = vim.fn.stdpath("data") .. "/mason/bin/jdtls"
    if vim.fn.executable(mason_bin) == 1 then
        return mason_bin
    end
    return nil
end

local function detect_java_runtimes()
    local runtimes = {}
    local candidates = {
        {
            name = "JavaSE-21",
            paths = {
                "/usr/lib/jvm/java-21-openjdk-amd64",
                "/usr/lib/jvm/java-21-openjdk",
                "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
            },
        },
        {
            name = "JavaSE-17",
            paths = { "/usr/lib/jvm/java-17-openjdk-amd64", "/usr/lib/jvm/java-17-openjdk" },
        },
        {
            name = "JavaSE-11",
            paths = {
                "/usr/lib/jvm/java-11-openjdk-amd64",
                "/usr/lib/jvm/java-11-openjdk",
                "/opt/homebrew/opt/openjdk@11/libexec/openjdk.jdk/Contents/Home",
            },
        },
    }
    for _, item in ipairs(candidates) do
        for _, p in ipairs(item.paths) do
            if vim.fn.isdirectory(p) == 1 then
                table.insert(runtimes, { name = item.name, path = p })
                break
            end
        end
    end
    return #runtimes > 0 and runtimes or nil
end

local function build_jdtls_server_config()
    local jdtls_bin = resolve_jdtls_bin()
    if not (deps.has_java and jdtls_bin) then
        return { enabled = false }
    end

    local lombok_jar = vim.fn.stdpath("data") .. "/mason/share/jdtls/lombok.jar"
    local base_handlers = vim.lsp.handlers

    return {
        enabled = true,
        cmd = function(dispatchers, config)
            local total_mem_gb = math.floor((vim.uv.get_total_memory() or 0) / (1024 ^ 3))
            local xmx = total_mem_gb >= 24 and "8G" or (total_mem_gb >= 16 and "6G" or "4G")
            local root_key = config.root_dir
                    and (vim.fs.basename(config.root_dir) .. "-" .. vim.fn.sha256(config.root_dir):sub(1, 10))
                or "default"
            local data_dir = vim.fn.stdpath("cache") .. "/jdtls-inlay/" .. root_key
            local cmd = {
                jdtls_bin,
                "-data",
                data_dir,
                "--jvm-arg=-Xms512m",
                "--jvm-arg=-Xmx" .. xmx,
                "--jvm-arg=-XX:+UseG1GC",
                "--jvm-arg=-XX:+UseStringDeduplication",
                "--jvm-arg=-Djava.import.generatesMetadataFilesAtProjectRoot=false",
            }
            if vim.fn.filereadable(lombok_jar) == 1 then
                table.insert(cmd, "--jvm-arg=-javaagent:" .. lombok_jar)
            end
            return vim.lsp.rpc.start(cmd, dispatchers, {
                cwd = config.cmd_cwd,
                env = config.cmd_env,
                detached = config.detached,
            })
        end,
        -- Minimal client capabilities: overwrite merged "*" capabilities right before initialize
        before_init = function(params)
            local base = vim.lsp.protocol.make_client_capabilities()
            local td = base.textDocument or {}
            params.capabilities = {
                general = base.general,
                textDocument = {
                    synchronization = td.synchronization,
                    inlayHint = td.inlayHint,
                },
                workspace = {
                    configuration = true,
                    workspaceFolders = true,
                },
            }
        end,
        handlers = {
            -- Suppress all jdtls diagnostics; Lathe owns diagnostics
            ["textDocument/publishDiagnostics"] = function() end,
            ["textDocument/diagnostic"] = function()
                return { kind = "full", items = {} }
            end,
            -- Block dynamic capability registrations except inlay hints
            ["client/registerCapability"] = function(err, params, ctx)
                if type(params) == "table" and type(params.registrations) == "table" then
                    local allowed = vim.tbl_filter(function(reg)
                        return reg.method == "textDocument/inlayHint" or reg.method == "inlayHint/resolve"
                    end, params.registrations)
                    if #allowed == 0 then
                        return vim.NIL
                    end
                    params = vim.tbl_extend("force", params, { registrations = allowed })
                end
                return base_handlers["client/registerCapability"](err, params, ctx)
            end,
        },
        on_init = function(client)
            strip_to_inlay_hints_only(client)
        end,
        on_attach = function(client, bufnr)
            strip_to_inlay_hints_only(client)
            if vim.lsp.inlay_hint and bufnr then
                vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
            end
        end,
        settings = {
            redhat = {
                telemetry = { enabled = false },
            },
            java = {
                autobuild = { enabled = false },
                nullAnalysis = { mode = "disabled" },
                referencesCodeLens = { enabled = false },
                implementationsCodeLens = { enabled = false },
                format = { enabled = false },
                completion = { enabled = false },
                signatureHelp = { enabled = false },
                import = {
                    exclusions = {
                        "**/node_modules/**",
                        "**/.metadata/**",
                        "**/.lathe/**",
                    },
                },
                configuration = {
                    runtimes = detect_java_runtimes(),
                },
                inlayHints = {
                    parameterNames = {
                        enabled = "all",
                        suppressWhenSameNameNumbered = false,
                        exclusions = {},
                    },
                    parameterTypes = { enabled = true },
                    variableTypes = { enabled = true },
                    formatParameters = { enabled = true },
                },
            },
        },
    }
end

local function resolve_root(bufnr)
    local lathe = require("lathe")
    return lathe.get_root(bufnr) or vim.fs.root(vim.fn.getcwd(), lathe.ROOT_MARKER)
end

local function run_for_module(root, module_rel)
    local sync = require("lathe.sync")
    if not module_rel or module_rel == "" or module_rel == "." then
        sync.run(root, false)
    else
        sync.run(root, false, { module_rel })
    end
end

local uv = vim.uv or vim.loop

local function real_path(path)
    return (path and path ~= "" and uv.fs_realpath(path)) or path
end

local function fallback_module_rel(bufnr, root)
    local fname = vim.api.nvim_buf_get_name(bufnr)
    if fname == "" then
        return nil
    end
    local real_fname = real_path(fname)
    local real_root = real_path(root)
    local mod_root = vim.fs.root(real_fname, BUILD_FILES)
    if mod_root and vim.startswith(mod_root, real_root .. "/") then
        return mod_root:sub(#real_root + 2)
    end
    return nil
end

--- Collect distinct reactor-relative module paths for all loaded file buffers under `root`.
--- Returns `nil` when no open buffers resolve to a submodule (or a root-level build file is open)
--- so the caller falls back to a full workspace sync.
local function collect_open_modules(root)
    local real_root = real_path(root)
    local seen, modules = {}, {}
    local has_root_buf = false

    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
            local name = real_path(vim.api.nvim_buf_get_name(buf))
            if name ~= "" and (name == real_root or vim.startswith(name, real_root .. "/")) then
                local mod = fallback_module_rel(buf, real_root)
                if mod and mod ~= "" then
                    if not seen[mod] then
                        seen[mod] = true
                        table.insert(modules, mod)
                    end
                elseif name:match("%.java$") or vim.tbl_contains(BUILD_FILES, vim.fs.basename(name)) then
                    has_root_buf = true
                end
            end
        end
    end

    if has_root_buf or #modules == 0 then
        return nil
    end
    table.sort(modules)
    return modules
end

local function sync_open_modules(root, capture_tests)
    local sync = require("lathe.sync")
    local modules = collect_open_modules(root)
    sync.run(root, capture_tests == true, modules)
end

--- Sync the Lathe workspace scoped to the current buffer's module (or explicit module args).
--- Falls back to a full workspace sync when the buffer belongs to the root module.
local function sync_module(bufnr, explicit_modules)
    bufnr = bufnr or vim.api.nvim_get_current_buf()
    local root = resolve_root(bufnr)
    if not root then
        vim.notify(
            "Lathe: no .lathe/ at or above this file, so there is no workspace to sync",
            vim.log.levels.WARN,
            { title = "Lathe" }
        )
        return
    end

    if explicit_modules and #explicit_modules > 0 then
        require("lathe.sync").run(root, false, explicit_modules)
        return
    end

    local util = require("lathe.util")
    local client = util.client(bufnr)
    local fname = vim.api.nvim_buf_get_name(bufnr)
    if client and fname ~= "" then
        util.exec(
            client,
            bufnr,
            require("lathe.commands").WORKSPACE_CONTEXT,
            { { uri = vim.uri_from_bufnr(bufnr) } },
            function(ctx)
                local mod = type(ctx) == "table" and ctx.moduleRel or nil
                run_for_module(root, mod or fallback_module_rel(bufnr, root))
            end,
            {
                on_error = function()
                    vim.schedule(function()
                        run_for_module(root, fallback_module_rel(bufnr, root))
                    end)
                end,
            }
        )
        return
    end

    run_for_module(root, fallback_module_rel(bufnr, root))
end

local function manifest_modules(root)
    local manifest = require("lathe.json").read(vim.fs.joinpath(root, ".lathe", "workspace.json"))
    local seen, modules = {}, {}
    for _, output in ipairs(manifest and manifest.outputs or {}) do
        local mod = output.module or ""
        if not seen[mod] then
            seen[mod] = true
            table.insert(modules, mod)
        end
    end
    table.sort(modules)
    return modules
end

--- Open a fuzzy picker over all workspace modules and sync the selected one.
local function pick_and_sync_module()
    local bufnr = vim.api.nvim_get_current_buf()
    local root = resolve_root(bufnr)
    if not root then
        vim.notify(
            "Lathe: no .lathe/ workspace found from the current buffer or cwd",
            vim.log.levels.WARN,
            { title = "Lathe" }
        )
        return
    end

    local util = require("lathe.util")
    local function open_picker(modules)
        if not modules or #modules == 0 then
            vim.notify("Lathe: no modules found — run :LatheSync or :LatheInit first", vim.log.levels.WARN)
            return
        end
        require("lathe.pick").pick({
            title = "Lathe: sync module",
            items = modules,
            format = util.module_label,
            on_choice = function(mod)
                if mod ~= nil then
                    run_for_module(root, mod)
                end
            end,
        })
    end

    local client = util.client(bufnr)
    if client then
        util.exec(client, bufnr, require("lathe.commands").WORKSPACE_MODULES, {}, open_picker, {
            on_error = function()
                vim.schedule(function()
                    open_picker(manifest_modules(root))
                end)
            end,
        })
        return
    end

    open_picker(manifest_modules(root))
end

return {
    -- Run jdtls strictly for inlay hints alongside Lathe until Lathe implements EG-091
    {
        "neovim/nvim-lspconfig",
        opts = function(_, opts)
            opts.servers = opts.servers or {}
            opts.servers.jdtls = build_jdtls_server_config()
        end,
    },

    -- Ensure Java (and XML for pom.xml) Treesitter parsers are installed for lathe.indent
    {
        "nvim-treesitter/nvim-treesitter",
        opts = { ensure_installed = { "java", "xml" } },
    },

    -- Register <leader>J group in which-key
    {
        "folke/which-key.nvim",
        optional = true,
        opts = function(_, opts)
            if deps.has_java then
                opts.spec = opts.spec or {}
                table.insert(opts.spec, { "<leader>J", group = "java (lathe)" })
            end
        end,
    },

    -- Lathe Java LSP client (server is installed/managed per project via Maven/Gradle or :LatheInit)
    {
        "ag-libs/lathe.nvim",
        enabled = deps.has_java,
        ft = "java",
        cmd = {
            "LatheStart",
            "LatheInit",
            "LatheSync",
            "LatheSyncModule",
            "LatheSyncOpen",
            "LatheSyncPick",
            "LatheSyncOutput",
        },
        event = { "BufReadPre pom.xml", "BufNewFile pom.xml" },
        main = "lathe",
        keys = {
            -- Setup & Sync
            { "<leader>Ji", "<cmd>LatheInit<cr>", desc = "Init project (.lathe/)" },
            { "<leader>JI", "<cmd>LatheInit!<cr>", desc = "Force re-init project" },
            { "<leader>JS", "<cmd>LatheStart<cr>", desc = "Start Lathe server" },
            { "<leader>Js", "<cmd>LatheSync<cr>", desc = "Sync full workspace" },
            { "<leader>Jm", "<cmd>LatheSyncModule<cr>", desc = "Sync current module" },
            { "<leader>JO", "<cmd>LatheSyncOpen<cr>", desc = "Sync open-buffer modules" },
            { "<leader>JM", pick_and_sync_module, desc = "Pick & sync module" },
            { "<leader>Jt", "<cmd>LatheSyncCaptureTest<cr>", desc = "Sync & capture tests" },
            { "<leader>Jo", "<cmd>LatheSyncOutput<cr>", desc = "Reopen sync output" },

            -- Editing, Navigation & Scaffolding
            { "<leader>Ja", "<cmd>LatheMissingImports<cr>", desc = "Add missing imports" },
            { "<leader>Jn", "<cmd>LatheNew<cr>", desc = "New Java type / test" },
            { "<leader>Jg", "<cmd>LatheGoToTest<cr>", desc = "Go to test / class" },
            { "<leader>Jh", "<cmd>LatheTypeHierarchy<cr>", desc = "Type hierarchy" },
            { "<leader>Ju", "<cmd>LatheInstances<cr>", desc = "Instantiation sites (new)" },
            { "<leader>Jr", "<cmd>LatheResourceFind<cr>", desc = "Find resource (project & deps)" },
            { "<leader>Jf", "<cmd>LatheFormat<cr>", desc = "Format (preserve imports fold)" },

            -- Run & Debug
            { "<leader>Jx", "<cmd>LatheRun<cr>", desc = "Run main / test under cursor" },
            { "<leader>Jp", function() require("lathe.run").pick() end, desc = "Pick & run saved config" },
            { "<leader>Jl", "<cmd>LatheRunLast<cr>", desc = "Re-run last config" },
            { "<leader>Jw", "<cmd>LatheRunSave<cr>", desc = "Save run config under cursor" },
            { "<leader>Jk", "<cmd>LatheRunStop<cr>", desc = "Stop active run / debug" },
            { "<leader>Jc", "<cmd>LatheRunOutput<cr>", desc = "Toggle run console output" },
            { "<leader>Jd", "<cmd>LatheDebug<cr>", desc = "Debug test / main under cursor" },
        },
        opts = function()
            local ok_blink, blink = pcall(require, "blink.cmp")
            return {
                capabilities = ok_blink
                        and blink.get_lsp_capabilities
                        and blink.get_lsp_capabilities(nil, true)
                    or nil,
                -- Conform handles format-on-save (preferring Lathe's LSP formatter when configured,
                -- falling back to google-java-format). :LatheFormat remains available on demand.
                format_on_save = false,
            }
        end,
        config = function(_, opts)
            require("lathe").setup(opts)

            -- Scope server-triggered build-file sync prompts (`lathe/sync`) to open-buffer modules
            -- instead of running a full 100+ module sync automatically.
            vim.lsp.handlers["lathe/sync"] = function(_err, result)
                if result and result.workspaceRoot then
                    sync_open_modules(result.workspaceRoot, result.captureTests)
                end
            end

            vim.api.nvim_create_user_command("LatheSyncModule", function(cmd)
                sync_module(vim.api.nvim_get_current_buf(), cmd.fargs)
            end, {
                nargs = "*",
                desc = "Lathe: sync current module (or specified modules) via .lathe/lathe-sync.sh",
            })

            vim.api.nvim_create_user_command("LatheSyncOpen", function()
                local root = resolve_root(vim.api.nvim_get_current_buf())
                if not root then
                    vim.notify(
                        "Lathe: no .lathe/ at or above this file, so there is no workspace to sync",
                        vim.log.levels.WARN,
                        { title = "Lathe" }
                    )
                    return
                end
                sync_open_modules(root, false)
            end, {
                desc = "Lathe: sync only modules with open buffers",
            })

            vim.api.nvim_create_user_command("LatheSyncPick", function()
                pick_and_sync_module()
            end, {
                desc = "Lathe: pick a workspace module and sync it",
            })

            vim.api.nvim_create_autocmd("LspAttach", {
                group = vim.api.nvim_create_augroup("LatheUserKeymaps", { clear = true }),
                callback = function(args)
                    local client = vim.lsp.get_client_by_id(args.data.client_id)
                    if client and client.name == "lathe" then
                        vim.keymap.set("n", "<leader>cu", function()
                            sync_module(args.buf)
                        end, { buffer = args.buf, desc = "Lathe: Sync current module" })
                    end
                end,
            })
        end,
    },

    -- Wire Lathe's neotest adapter automatically if nvim-neotest/neotest is enabled later
    {
        "nvim-neotest/neotest",
        optional = true,
        opts = function(_, opts)
            opts.adapters = opts.adapters or {}
            table.insert(opts.adapters, require("lathe.neotest"))
        end,
    },
}
