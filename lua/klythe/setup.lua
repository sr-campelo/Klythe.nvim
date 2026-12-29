require 'mini.pairs'.setup {}

require 'ibl'.setup {}

require 'gitsigns'.setup {
  signs = {
    add          = { text = "+" },
    change       = { text = "!" },
    delete       = { text = "_" },
    topdelete    = { text = "‾" },
    changedelete = { text = "~" },
    untracked    = { text = "+" },
  },
}

require 'typst-preview'.setup {}

require 'zen-mode'.setup {}

require 'neo-tree'.setup {
  default_component_configs = {
    git_status = {
      symbols = {
        modified = '+',
        unstaged = '',
      },
    },
  },
  filesystem = {
    commands = {
      open = function (state)
        local node = state.tree:get_node()
        local path = node:get_id()

        if node.type == "directory" then
          require("neo-tree.sources.filesystem.commands").toggle_node(state)
          return
        end

        if path:match("%.pdf$") then
          vim.fn.jobstart({ "flatpak", "run", "org.kde.okular", path }, { detach = true })
          return
        end

        if path:match("%.epub$") then
          vim.fn.jobstart({ "flatpak", "run", "--command=ebook-viewer", "com.calibre_ebook.calibre", path }, { detach = true })
          return
        end

        require('neo-tree.sources.common.commands').open(state)
      end
    }
  }
}

require 'fzf-lua'.setup {
  files = {
    fd_opts = "--type f --exclude '*.pdf' --exclude '*.epub'",
    rg_opts = "--files --glob '!*.pdf' --glob '!*.epub'",
  },
  winopts = {
    preview = {
      wrap = true,
    },
  },
}

require 'mason'.setup {}

require 'klythe.wikilinks'.setup {}

require 'klythe.metadata'.setup()
