return {
    {
        "mfussenegger/nvim-lint",
        optional = true,
        opts = {
            linters = {
                ["markdownlint-cli2"] = {
                    args = { "--config", vim.fn.stdpath("config") .. "/.markdownlint.yaml", "-" },
                },
            },
        },
    },
    {
        "nvimtools/none-ls.nvim",
        optional = true,
        opts = function(_, opts)
            -- nvim-lint already runs markdownlint-cli2, so a second source reports every problem twice
            opts.sources = vim.tbl_filter(function(source)
                return source.name ~= "markdownlint-cli2"
            end, opts.sources or {})
        end,
    },
}
