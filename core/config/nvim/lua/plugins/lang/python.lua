local deps = require("config.deps")

return {
    {
        "neovim/nvim-lspconfig",
        opts = function(_, opts)
            local configs = require("lspconfig.configs")

            local inlay_hints_config = {
                callArgumentNames = "all",
                variableTypes = true,
                functionReturnTypes = true,
                pytestParameters = true,
            }

            -- Define Pyrefly LSP configuration if not present in nvim-lspconfig
            if not configs.pyrefly then
                configs.pyrefly = {
                    default_config = {
                        cmd = { "pyrefly", "lsp" },
                        filetypes = { "python" },
                        root_dir = function(fname)
                            local util = require("lspconfig.util")
                            return util.root_pattern(
                                "pyproject.toml",
                                "uv.lock",
                                "pyrefly.toml",
                                ".python-version",
                                "setup.py",
                                "setup.cfg",
                                "requirements.txt",
                                "Pipfile",
                                ".pyrefly",
                                ".git"
                            )(fname) or vim.fs.dirname(fname)
                        end,
                        single_file_support = true,
                        init_options = {
                            pyrefly = {
                                typeCheckingMode = "default",
                                analysis = {
                                    inlayHints = inlay_hints_config,
                                },
                            },
                        },
                        settings = {
                            python = {
                                pyrefly = {
                                    typeCheckingMode = "default",
                                },
                                analysis = {
                                    inlayHints = inlay_hints_config,
                                },
                            },
                            pyrefly = {
                                typeCheckingMode = "default",
                                analysis = {
                                    inlayHints = inlay_hints_config,
                                },
                            },
                        },
                    },
                }
            end

            opts.inlay_hints = opts.inlay_hints or {}
            opts.inlay_hints.enabled = true

            opts.servers = opts.servers or {}

            -- Configure Pyrefly as the active Python LSP
            opts.servers.pyrefly = vim.tbl_deep_extend("force", {
                enabled = deps.has_python,
                init_options = {
                    pyrefly = {
                        typeCheckingMode = "default",
                        analysis = {
                            inlayHints = inlay_hints_config,
                        },
                    },
                },
                settings = {
                    python = {
                        pyrefly = {
                            typeCheckingMode = "default",
                        },
                        analysis = {
                            inlayHints = inlay_hints_config,
                        },
                    },
                    pyrefly = {
                        typeCheckingMode = "default",
                        analysis = {
                            inlayHints = inlay_hints_config,
                        },
                    },
                },
            }, opts.servers.pyrefly or {})

            opts.servers.ruff = vim.tbl_deep_extend("force", {
                enabled = deps.has_python,
                cmd_env = { RUFF_TRACE = "messages" },
                init_options = {
                    settings = {
                        logLevel = "error",
                        lint = {
                            extendSelect = {
                                "F", -- Pyflakes (F841: unused variables, F401: unused imports)
                                "ARG", -- flake8-unused-arguments (ARG001-ARG005: unused args)
                                "B007", -- flake8-bugbear (B007: unused loop variables)
                                "B014", -- flake8-bugbear (B014: duplicate handler exception)
                                "B025", -- flake8-bugbear (B025: duplicate try block exception)
                                "UP036", -- pyupgrade (UP036: unreachable version block)
                            },
                        },
                    },
                },
            }, opts.servers.ruff or {})

            -- Explicitly disable other Python LSP servers to ensure Pyrefly is the default
            opts.servers.pyright = vim.tbl_deep_extend("force", opts.servers.pyright or {}, {
                enabled = false,
                autostart = false,
            })
            opts.servers.basedpyright = vim.tbl_deep_extend("force", opts.servers.basedpyright or {}, {
                enabled = false,
                autostart = false,
            })
            opts.servers.pylsp = vim.tbl_deep_extend("force", opts.servers.pylsp or {}, {
                enabled = false,
                autostart = false,
            })

            opts.setup = opts.setup or {}
            opts.setup.pyrefly = function()
                Snacks.util.lsp.on({ name = "pyrefly" }, function(buffer, client)
                    if client:supports_method("textDocument/inlayHint") and vim.lsp.inlay_hint then
                        vim.lsp.inlay_hint.enable(true, { bufnr = buffer })
                    end
                end)
            end

            return opts
        end,
    },
    {
        "linux-cultist/venv-selector.nvim",
        opts = function(_, opts)
            opts.search = opts.search or {}
            opts.search.pyenv = false

            local uv_python_dir = vim.env.UV_PYTHON_INSTALL_DIR
            if not uv_python_dir or uv_python_dir == "" then
                local data_home = vim.env.XDG_DATA_HOME
                if not data_home or data_home == "" then
                    data_home = vim.fn.expand("~/.local/share")
                end
                uv_python_dir = data_home .. "/uv/python"
            end

            if vim.fn.isdirectory(uv_python_dir) == 1 then
                opts.search.uv_python = {
                    command = string.format(
                        "$FD '/bin/python$' %s --no-ignore-vcs --full-path --color never",
                        vim.fn.shellescape(uv_python_dir)
                    ),
                    type = "uv",
                }
            end
        end,
    },
    {
        "stevearc/conform.nvim",
        opts = {
            formatters_by_ft = {
                python = { "ruff_format", "ruff_organize_imports" },
            },
        },
    },
}
