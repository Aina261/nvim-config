-- Shows an animated GIF (assets/saved.gif) in the top-right corner of the
-- screen for a moment each time a file is saved. Drawn as an iTerm2 inline
-- image (OSC 1337), like media_viewer; does nothing in other terminals.
local M = {}

local SHOW_MS = 6000
local COLS, ROWS = 14, 7 -- terminal cells (cells are ~2x taller than wide)

local ESC = '\27'
local gif_path = vim.fn.stdpath('config') .. '/assets/saved.gif'
local data
local timer

local function send(s)
  if vim.api.nvim_ui_send then
    vim.api.nvim_ui_send(s)
  else
    io.stdout:write(s)
    io.stdout:flush()
  end
end

local function load()
  if data == nil then
    local f = io.open(gif_path, 'rb')
    data = f and f:read('*a') or false
    if f then
      f:close()
    end
  end
  return data
end

local function hide()
  if timer then
    timer:stop()
    timer:close()
    timer = nil
  end
  vim.cmd('mode') -- clear + repaint every cell (redraw! sends nothing to the TUI), wiping the image
end

local function show()
  local bytes = load()
  if not bytes or vim.env.TERM_PROGRAM ~= 'iTerm.app' then
    return
  end
  local col = math.max(1, vim.o.columns - COLS + 1)
  local osc = ('%s]1337;File=inline=1;size=%d;width=%d;height=%d;preserveAspectRatio=1:%s\7'):format(
    ESC,
    #bytes,
    COLS,
    ROWS,
    vim.base64.encode(bytes)
  )
  -- Save the cursor, jump to the top-right corner, print, restore the cursor.
  send(('%s7%s[1;%dH%s%s8'):format(ESC, ESC, col, osc, ESC))
  if timer then
    timer:stop()
    timer:close()
  end
  timer = vim.uv.new_timer()
  timer:start(SHOW_MS, 0, vim.schedule_wrap(hide))
end

function M.setup()
  vim.api.nvim_create_autocmd('BufWritePost', {
    group = vim.api.nvim_create_augroup('SaveGif', { clear = true }),
    callback = function(args)
      if vim.bo[args.buf].buftype == '' then
        show()
      end
    end,
  })
end

return M
