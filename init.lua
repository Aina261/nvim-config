-- Neovim IDE configuration (requires Neovim 0.11+).
-- The leader keys must be set before any keymap or plugin is loaded.
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

require('config.options')
require('config.keymaps')
require('config.diagnostics')
require('config.help')
require('config.lazy')

-- Local viewers (not lazy.nvim specs: specs sharing the config dir get merged).
require('office_viewer').setup()
require('media_viewer').setup()
require('save_gif').setup()

print('✓ Neovim IDE configuration loaded!')
