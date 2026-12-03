-- Ranger-style presentation for mini.files.
--
-- mini.files normally nests one more column to the right every time you enter a directory.
-- Here the layout is fixed instead: parent | current | preview (width 1:3:4, no borders), so the
-- cursor stays horizontally in the same spot. Entering a directory shifts the content, it does
-- not add columns. A blank full-screen backdrop hides the open file (the terminal stays
-- transparent) and carries a ranger-like header (user@host path) and status line.
-- No icons; names are coloured by file type instead.
local M = {}

local uv = vim.uv or vim.loop
local ns = vim.api.nvim_create_namespace 'ranger_files'
local ns_chrome = vim.api.nvim_create_namespace 'ranger_files_chrome'
local RATIO = { 1, 3, 4 } -- parent : current : preview

-- Highlights --------------------------------------------------------------------------------
local function set_highlights()
  local function hl(name, val) vim.api.nvim_set_hl(0, name, val) end
  hl('RangerDir', { fg = '#61afef', bold = true, ctermfg = 4 })
  hl('RangerExec', { fg = '#98c379', bold = true, ctermfg = 2 })
  hl('RangerLink', { fg = '#56b6c2', ctermfg = 6 })
  hl('RangerMedia', { fg = '#c678dd', ctermfg = 5 })
  hl('RangerArchive', { fg = '#e06c75', ctermfg = 1 })
  hl('RangerHidden', { fg = '#7f848e', ctermfg = 8 })
  hl('RangerInfo', { fg = '#7f848e', ctermfg = 8 })
  hl('RangerUser', { fg = '#98c379', bold = true, ctermfg = 2 })
  hl('RangerPath', { fg = '#61afef', bold = true, ctermfg = 4 })
  hl('RangerName', { bold = true })
  -- selected row: cyan bar with dark text, like ranger
  hl('MiniFilesCursorLine', { bg = '#5ad4ee', fg = '#101010', bold = true, ctermbg = 6, ctermfg = 0 })
  -- no background of its own: a transparent terminal stays transparent
  hl('MiniFilesNormal', { bg = 'NONE' })
  hl('MiniFilesBorder', { bg = 'NONE' })
  hl('MiniFilesTitle', { bg = 'NONE' })
  hl('MiniFilesTitleFocused', { bg = 'NONE' })
end

local MEDIA = { png = 1, jpg = 1, jpeg = 1, gif = 1, webp = 1, svg = 1, bmp = 1, ico = 1, mp3 = 1, flac = 1, wav = 1, ogg = 1, mp4 = 1, mkv = 1, webm = 1, mov = 1, avi = 1, pdf = 1 }
local ARCHIVE = { zip = 1, tar = 1, gz = 1, tgz = 1, bz2 = 1, xz = 1, zst = 1, ['7z'] = 1, rar = 1, deb = 1, rpm = 1, iso = 1 }

local function name_hl(entry)
  local lst = uv.fs_lstat(entry.path)
  if lst and lst.type == 'link' then return 'RangerLink' end
  if entry.fs_type == 'directory' then return 'RangerDir' end
  local ext = entry.name:match '%.([^.]+)$'
  ext = ext and ext:lower()
  if ext and MEDIA[ext] then return 'RangerMedia' end
  if ext and ARCHIVE[ext] then return 'RangerArchive' end
  local st = uv.fs_stat(entry.path)
  if st and bit.band(st.mode, tonumber('111', 8)) ~= 0 then return 'RangerExec' end
  if vim.startswith(entry.name, '.') then return 'RangerHidden' end
  return nil
end

local function human_size(n)
  local units = { 'B', 'K', 'M', 'G', 'T' }
  local i = 1
  while n >= 1024 and i < #units do
    n = n / 1024
    i = i + 1
  end
  if i == 1 then return string.format('%d B', n) end
  return (string.format('%.2f %s', n, units[i]):gsub('%.00', '.0'))
end

local function dir_count(path)
  local h = uv.fs_scandir(path)
  if not h then return nil end
  local n = 0
  while uv.fs_scandir_next(h) do
    n = n + 1
    if n >= 9999 then break end
  end
  return n
end

local function perms(mode, ftype)
  local t = ({ directory = 'd', link = 'l' })[ftype] or '-'
  local s = ''
  for i = 8, 0, -1 do
    local on = bit.band(mode, bit.lshift(1, i)) ~= 0
    s = s .. (on and ({ 'x', 'w', 'r' })[(i % 3) + 1] or '-')
  end
  return t .. s
end

-- Per-buffer decoration: colour by type, count/size at the right edge -----------------------
local function decorate(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local mf = require 'mini.files'
  for line = 1, vim.api.nvim_buf_line_count(buf) do
    local entry = mf.get_fs_entry(buf, line)
    if entry then
      local hl = name_hl(entry)
      local text = vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1] or ''
      if hl then
        pcall(vim.api.nvim_buf_set_extmark, buf, ns, line - 1, 0, { end_col = #text, hl_group = hl })
      end
      local info
      if entry.fs_type == 'directory' then
        local n = dir_count(entry.path)
        info = n and tostring(n) or nil
      else
        local st = uv.fs_stat(entry.path)
        info = st and human_size(st.size) or nil
      end
      local win = vim.fn.bufwinid(buf)
      local width = win > 0 and vim.api.nvim_win_get_width(win) or 0
      if info and (width == 0 or vim.fn.strdisplaywidth(entry.name) + #info + 3 <= width) then
        pcall(vim.api.nvim_buf_set_extmark, buf, ns, line - 1, 0, {
          virt_text = { { info .. ' ', 'RangerInfo' } },
          virt_text_pos = 'right_align',
          hl_mode = 'combine',
        })
      end
    end
  end
end

-- Backdrop with header and status line ------------------------------------------------------
local backdrop = { win = nil, buf = nil }

local function close_backdrop()
  if backdrop.win and vim.api.nvim_win_is_valid(backdrop.win) then vim.api.nvim_win_close(backdrop.win, true) end
  if backdrop.buf and vim.api.nvim_buf_is_valid(backdrop.buf) then vim.api.nvim_buf_delete(backdrop.buf, { force = true }) end
  backdrop.win, backdrop.buf = nil, nil
end

local function area_height() return math.max(3, vim.o.lines - vim.o.cmdheight) end

local function open_backdrop()
  close_backdrop()
  backdrop.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[backdrop.buf].bufhidden = 'wipe'
  local h = area_height()
  vim.api.nvim_buf_set_lines(backdrop.buf, 0, -1, false, vim.fn['repeat']({ '' }, h))
  backdrop.win = vim.api.nvim_open_win(backdrop.buf, false, {
    relative = 'editor', row = 0, col = 0, width = vim.o.columns, height = h,
    style = 'minimal', focusable = false, zindex = 5, -- below mini.files windows (99)
  })
  vim.wo[backdrop.win].winhighlight = 'Normal:Normal'
end

local function update_chrome()
  if not (backdrop.buf and vim.api.nvim_buf_is_valid(backdrop.buf)) then return end
  local mf = require 'mini.files'
  local state = mf.get_explorer_state()
  if not state then return end
  local dir = state.branch[state.depth_focus]
  if not dir then return end
  local buf = vim.api.nvim_get_current_buf()
  local entry = vim.bo[buf].filetype == 'minifiles' and mf.get_fs_entry() or nil

  -- header: user@host /path/ name
  local user = (os.getenv 'USER' or 'user') .. '@' .. (uv.os_gethostname() or 'host')
  local path = vim.fn.fnamemodify(dir, ':~'):gsub('/$', '') .. '/'
  local name = entry and entry.name or ''
  local header = user .. ' ' .. path .. name

  -- status: perms size mtime ........ index/total
  local status, right = '', ''
  if entry then
    local lst = uv.fs_lstat(entry.path)
    if lst then
      local size = entry.fs_type == 'directory' and tostring(dir_count(entry.path) or '') or human_size(lst.size)
      status = string.format('%s  %s  %s', perms(lst.mode, lst.type), size, os.date('%Y-%m-%d %H:%M', lst.mtime.sec))
    end
    right = string.format('%d/%d', vim.api.nvim_win_get_cursor(0)[1], vim.api.nvim_buf_line_count(buf))
  end
  local h = area_height()
  local gap = math.max(1, vim.o.columns - vim.fn.strdisplaywidth(status) - #right - 1)
  local footer = status .. string.rep(' ', gap) .. right

  vim.api.nvim_buf_set_lines(backdrop.buf, 0, 1, false, { header })
  vim.api.nvim_buf_set_lines(backdrop.buf, h - 1, h, false, { footer })
  vim.api.nvim_buf_clear_namespace(backdrop.buf, ns_chrome, 0, -1)
  local function mark(line, s, e, group)
    pcall(vim.api.nvim_buf_set_extmark, backdrop.buf, ns_chrome, line, s, { end_col = e, hl_group = group })
  end
  mark(0, 0, #user, 'RangerUser')
  mark(0, #user + 1, #user + 1 + #path, 'RangerPath')
  mark(0, #user + 1 + #path, #header, 'RangerName')
  mark(h - 1, 0, #footer, 'RangerInfo')
end

-- Fixed 3-column geometry --------------------------------------------------------------------
local function layout()
  local mf = require 'mini.files'
  local state = mf.get_explorer_state()
  if not state then return end
  local cols = vim.o.columns
  local total = RATIO[1] + RATIO[2] + RATIO[3]
  local w1 = math.floor(cols * RATIO[1] / total)
  local w2 = math.floor(cols * RATIO[2] / total)
  local w3 = cols - w1 - w2
  local geom = { [-1] = { 0, w1 }, [0] = { w1, w2 }, [1] = { w1 + w2, w3 } }
  local height = math.max(1, area_height() - 2) -- minus header and status line

  -- depth of each window = index of its path in the branch
  local depth_of = {}
  for i, p in ipairs(state.branch) do depth_of[p] = i end
  for _, w in ipairs(state.windows) do
    if vim.api.nvim_win_is_valid(w.win_id) then
      local rel = (depth_of[w.path] or state.depth_focus) - state.depth_focus
      local g = geom[rel]
      if g then
        pcall(vim.api.nvim_win_set_config, w.win_id, {
          relative = 'editor', row = 1, col = g[1], width = g[2], height = height, border = 'none', hide = false,
        })
        local b = vim.api.nvim_win_get_buf(w.win_id)
        if vim.b[b].ranger_w ~= g[2] then -- width changed: redo the right-edge info (it hides when too narrow)
          vim.b[b].ranger_w = g[2]
          decorate(b)
        end
        vim.wo[w.win_id].cursorline = rel ~= 1 -- no selection bar in the preview column
        vim.wo[w.win_id].winblend = 0
      else
        pcall(vim.api.nvim_win_set_config, w.win_id, { hide = true })
      end
    end
  end
end

-- Go to the parent directory, but keep the invariant that a parent column always exists
-- (mini.files would otherwise leave an empty left column at the top of the branch).
function M.go_out(trim)
  local mf = require 'mini.files'
  mf.go_out()
  if trim then mf.trim_right() end
  local state = mf.get_explorer_state()
  if state and state.depth_focus == 1 then
    local top = state.branch[1]
    local parent = vim.fs.dirname(top)
    if parent and parent ~= top then
      local branch = { parent }
      for _, p in ipairs(state.branch) do table.insert(branch, p) end
      mf.set_branch(branch, { depth_focus = 2 })
    end
  end
end

function M.setup(mf)
  set_highlights()
  local group = vim.api.nvim_create_augroup('RangerFiles', { clear = true })
  vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = set_highlights })

  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'MiniFilesExplorerOpen',
    callback = function()
      open_backdrop()
      -- always show the parent column: open with the parent directory in the branch
      local state = mf.get_explorer_state()
      if state and state.depth_focus == 1 then
        local dir = state.branch[1]
        local parent = vim.fs.dirname(dir)
        if parent and parent ~= dir then
          local ok = pcall(function()
            local branch = { parent }
            for _, p in ipairs(state.branch) do table.insert(branch, p) end
            mf.set_branch(branch, { depth_focus = 2 })
          end)
          if not ok then return end
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd('User', { group = group, pattern = 'MiniFilesExplorerClose', callback = close_backdrop })
  vim.api.nvim_create_autocmd('VimResized', {
    group = group,
    callback = function()
      if backdrop.win and vim.api.nvim_win_is_valid(backdrop.win) then
        open_backdrop()
        layout()
        update_chrome()
      end
    end,
  })
  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'MiniFilesBufferUpdate',
    callback = function(args) decorate(args.data.buf_id) end,
  })
  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'MiniFilesWindowUpdate',
    callback = function()
      layout()
      update_chrome()
    end,
  })
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = group,
    callback = function()
      if vim.bo.filetype == 'minifiles' then update_chrome() end
    end,
  })
end

return M
