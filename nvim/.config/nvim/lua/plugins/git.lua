return {
  {
    "dlyongemallo/diffview-plus.nvim",
    commit = "8d2a7b28a38e91fea163e27da7dc2fd885e708ff",
    config = function()
      require("diffview").setup()

      vim.keymap.set("n", "<leader>gdw", "<cmd>DiffviewClose<CR>")
      vim.keymap.set("n", "<leader>gdd", "<cmd>DiffviewOpen<CR>")
      vim.keymap.set("n", "<leader>gdm", function()
        require("functions.get_default_branch")
        local default_branch = GetDefaultGitBranch()
        print(default_branch)
        vim.cmd.DiffviewOpen(default_branch)
      end, { desc = "Open diffview with default branch" }
      )
      vim.keymap.set("n", "<leader>gdf", "<cmd>DiffviewFileHistory %<CR>")
    end,
  },
  {
    "ldelossa/gh.nvim",
    dependencies = {
      {
        "ldelossa/litee.nvim",
        config = function()
          require("litee.lib").setup()
        end,
      },
    },
    config = function()
      require("litee.gh").setup()
    end,
  },
  {
    "lewis6991/gitsigns.nvim",
    config = function()
      local gitsigns = require("gitsigns")
      vim.keymap.set('n', '<leader>tw', gitsigns.toggle_word_diff)
      vim.keymap.set('n', ']g', function() gitsigns.nav_hunk('next') end, { desc = "Next git hunk" })
      vim.keymap.set('n', '[g', function() gitsigns.nav_hunk('prev') end, { desc = "Prev git hunk" })
      gitsigns.setup({
        current_line_blame = true,
      })
    end,
  },
}
