-- Leader configuration
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

-- Mappings
require 'klythe.keymaps'
require 'klythe.mappings'

-- Custom plugins
require 'klythe.wikilinks'
require 'klythe.metadata'
require 'klythe.fzf-metadata'

-- Pack
require 'klythe.pack'
require 'klythe.setup'

-- Lsp config
require 'klythe.lsp'

-- Snippets
require 'klythe.snippets'

-- Colorscheme
vim.cmd.colorscheme 'retro'

