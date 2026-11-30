return {
  -- Local plugin (see `lua/media_viewer.lua`): shows images as iTerm2 inline
  -- images and videos as a poster frame. It must load at startup to take over
  -- those buffers.
  {
    name = 'media-viewer',
    dir = vim.fn.stdpath('config'),
    lazy = false,
    config = function()
      require('media_viewer').setup()
    end,
  },
}
