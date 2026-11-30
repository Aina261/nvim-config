-- Image and video viewer for iTerm2.
--
-- Images (.png, .jpg, .gif, .webp, ...) are drawn as iTerm2 inline images
-- (OSC 1337), scaled to fit the window; animated GIFs play. Videos cannot play
-- inside a terminal, so a poster frame is shown instead (extracted with
-- `ffmpeg` when installed, otherwise with macOS Quick Look's `qlmanage`).
-- `<CR>` or `o` opens the file with the default macOS app (`open`).
-- No plugin dependency. `.svg` is left alone so it still opens as text.
local M = {}

local IMAGE_EXT = { 'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'tiff', 'tif', 'heic', 'avif', 'ico' }
local VIDEO_EXT = { 'mp4', 'mov', 'm4v', 'mkv', 'webm', 'avi', 'wmv', 'flv', 'mpg', 'mpeg' }

-- Larger files (except GIFs, which would lose their animation) are downscaled
-- with `sips` (built into macOS) before being sent to the terminal.
local MAX_BYTES = 5 * 1024 * 1024
local MAX_PIXELS = 2400

local ESC = '\27'
local group = vim.api.nvim_create_augroup('MediaViewer', { clear = true })
local tmpdir

local function ext_of(path)
  return (path:match('%.([^./]+)$') or ''):lower()
end

local function is_video(path)
  return vim.tbl_contains(VIDEO_EXT, ext_of(path))
end

local function human_size(bytes)
  if bytes >= 1024 * 1024 then
    return ('%.1f MB'):format(bytes / 1024 / 1024)
  end
  return ('%.0f KB'):format(bytes / 1024)
end

local function temp_file(name)
  tmpdir = tmpdir or vim.fn.tempname()
  vim.fn.mkdir(tmpdir, 'p')
  return tmpdir .. '/' .. name
end

local function send(s)
  if vim.api.nvim_ui_send then
    vim.api.nvim_ui_send(s)
  else
    io.stdout:write(s)
    io.stdout:flush()
  end
end

---Draws `file` (an image) in the window `win`, below the caption line.
local function draw(win, file)
  local f = io.open(file, 'rb')
  if not f then
    return
  end
  local data = f:read('*a')
  f:close()
  local pos = vim.fn.win_screenpos(win)
  local cols = vim.api.nvim_win_get_width(win)
  local rows = vim.api.nvim_win_get_height(win) - 1
  if rows < 1 then
    return
  end
  local osc = ('%s]1337;File=inline=1;size=%d;width=%d;height=%d;preserveAspectRatio=1:%s\7'):format(
    ESC,
    #data,
    cols,
    rows,
    vim.base64.encode(data)
  )
  -- Save the cursor, jump below the caption, print, restore the cursor.
  send(('%s7%s[%d;%dH%s%s8'):format(ESC, ESC, pos[1] + 1, pos[2], osc, ESC))
end

---Fills the buffer with the caption plus blank lines (so no `~` is drawn
---where the image goes), then draws the image.
local function render(buf)
  local win = vim.fn.bufwinid(buf)
  if win == -1 then
    return
  end
  local state = vim.b[buf].media
  local lines = { state.caption }
  for _ = 2, vim.api.nvim_win_get_height(win) do
    lines[#lines + 1] = ''
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.cmd('redraw')
  if state.image then
    draw(win, state.image)
  end
end

---Produces the image file to show: the file itself, a downscaled copy, or a
---video poster frame. Calls `cb(path|nil, err)` asynchronously.
local function prepare(path, cb)
  local size = vim.uv.fs_stat(path).size
  local ext = ext_of(path)
  local name = vim.fn.fnamemodify(path, ':t')
  if is_video(path) then
    if vim.fn.executable('ffmpeg') == 1 then
      local out = temp_file(name .. '.png')
      vim.system(
        { 'ffmpeg', '-y', '-loglevel', 'error', '-ss', '1', '-i', path, '-frames:v', '1', out },
        {},
        function(res)
          if res.code ~= 0 or not vim.uv.fs_stat(out) then
            -- Clip shorter than 1 s: take the first frame.
            vim.system({ 'ffmpeg', '-y', '-loglevel', 'error', '-i', path, '-frames:v', '1', out }, {}, function(r2)
              cb(r2.code == 0 and out or nil, 'ffmpeg could not read this video')
            end)
          else
            cb(out)
          end
        end
      )
    else
      local dir = temp_file('ql_' .. vim.fn.sha256(path):sub(1, 8))
      vim.fn.mkdir(dir, 'p')
      vim.system({ 'qlmanage', '-t', '-s', tostring(MAX_PIXELS), '-o', dir, path }, {}, function()
        local out = dir .. '/' .. name .. '.png'
        cb(vim.uv.fs_stat(out) and out or nil, 'no preview available (install ffmpeg for more formats)')
      end)
    end
  elseif size > MAX_BYTES and ext ~= 'gif' then
    local out = temp_file(vim.fn.sha256(path):sub(1, 8) .. '.png')
    vim.system(
      { 'sips', '-s', 'format', 'png', '-Z', tostring(MAX_PIXELS), path, '--out', out },
      {},
      function(res)
        cb(res.code == 0 and out or path)
      end
    )
  else
    cb(path)
  end
end

local function open_buffer(buf, path)
  path = vim.fn.fnamemodify(path, ':p')
  local stat = vim.uv.fs_stat(path)
  if not stat then
    return
  end
  local video = is_video(path)
  local kind = video and 'video' or 'image'
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'media'
  vim.b[buf].media = {
    caption = ('  %s  ·  %s  ·  %s  ·  <CR> open with the default app'):format(
      vim.fn.fnamemodify(path, ':t'),
      kind,
      human_size(stat.size)
    ),
  }
  for _, lhs in ipairs({ '<CR>', 'o' }) do
    vim.keymap.set('n', lhs, function()
      vim.system({ 'open', path })
    end, { buffer = buf, desc = 'Open with the default app' })
  end

  local win = vim.fn.bufwinid(buf)
  if win ~= -1 then
    for _, opt in ipairs({ 'number', 'relativenumber', 'cursorline', 'list', 'wrap', 'foldenable' }) do
      vim.wo[win][opt] = false
    end
    vim.wo[win].signcolumn = 'no'
  end

  vim.api.nvim_create_autocmd('BufWinEnter', {
    group = group,
    buffer = buf,
    callback = function()
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(buf) then
          render(buf)
        end
      end)
    end,
  })
  -- Wiping the buffer: repaint the screen so no image remains.
  vim.api.nvim_create_autocmd('BufWinLeave', {
    group = group,
    buffer = buf,
    callback = function()
      vim.schedule(function()
        vim.cmd('redraw!')
      end)
    end,
  })

  render(buf) -- caption only, until the image is ready
  prepare(path, function(image, err)
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      local st = vim.b[buf].media
      if image then
        st.image = image
      elseif err then
        st.caption = st.caption .. '  ·  ' .. err
      end
      vim.b[buf].media = st
      render(buf)
    end)
  end)
end

function M.setup()
  local patterns = {}
  for _, list in ipairs({ IMAGE_EXT, VIDEO_EXT }) do
    for _, ext in ipairs(list) do
      patterns[#patterns + 1] = '*.' .. ext
      patterns[#patterns + 1] = '*.' .. ext:upper()
    end
  end
  vim.api.nvim_create_autocmd('BufReadCmd', {
    group = group,
    pattern = patterns,
    callback = function(args)
      open_buffer(args.buf, args.file)
    end,
  })
  vim.api.nvim_create_autocmd({ 'WinResized', 'VimResized' }, {
    group = group,
    callback = function()
      vim.schedule(function()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          local buf = vim.api.nvim_win_get_buf(win)
          if vim.bo[buf].filetype == 'media' and vim.b[buf].media then
            vim.cmd('redraw!')
            render(buf)
          end
        end
      end)
    end,
  })
end

return M
