-- Ranger-like file navigation (miller columns: parent | current | preview).
-- h = parent, l/Enter = enter directory / open file, j/k = move, zh = toggle hidden,
-- gh = home, gc = cwd, <C-s>/<C-v>/<C-t> = open in split/vsplit/tab.
-- Edit the buffer to rename/delete/create entries, then `=` to apply.
-- A blank backdrop float hides the open file behind the explorer (terminal stays transparent).
return {
  {
    'echasnovski/mini.files',
    version = false,
    dependencies = {
      {
        'echasnovski/mini.icons',
        -- Default folder glyph (U+F024B) is outside the BMP and often missing from
        -- terminal font fallbacks; use the Font Awesome folder (U+F07B) instead.
        opts = {
          -- No-font fallback: start nvim with NVIM_ASCII_ICONS=1 (or vim.g.have_nerd_font = false)
          -- to get plain ASCII icons instead of tofu boxes when the terminal has no Nerd Font.
          style = (vim.env.NVIM_ASCII_ICONS or vim.g.have_nerd_font == false) and 'ascii' or 'glyph',
          default = {
            directory = { glyph = '\u{f07b}' },
          },
        },
      },
    },
    keys = {
      {
        '<leader>pv',
        function()
          local mf = require('mini.files')
          -- open at the current file; fall back to cwd for unnamed/non-file buffers
          if not mf.close() then
            local path = vim.api.nvim_buf_get_name(0)
            if path == '' or vim.fn.filereadable(path) == 0 then
              path = nil
            end
            mf.open(path, false)
          end
        end,
        desc = 'Open file explorer',
      },
    },
    opts = {
      mappings = {
        go_in = 'L', -- enter directory, keep explorer open
        go_in_plus = 'l', -- enter directory / open file and close explorer
        go_out = 'H', -- parent, keep cursor in place
        go_out_plus = 'h', -- parent
      },
      -- width_preview is recomputed on every open (see MiniFilesExplorerOpen below)
      windows = { preview = true, width_focus = 40, width_nofocus = 22, width_preview = 70 },
    },
    config = function(_, opts)
      local mf = require('mini.files')
      mf.setup(opts)

      local group = vim.api.nvim_create_augroup('MiniFilesRanger', { clear = true })

      -- Backdrop: blank full-screen float behind the explorer so the open file does not show
      -- through. Its cells have no background of their own, so a transparent terminal stays
      -- transparent.
      local backdrop_win, backdrop_buf
      local function close_backdrop()
        if backdrop_win and vim.api.nvim_win_is_valid(backdrop_win) then
          vim.api.nvim_win_close(backdrop_win, true)
        end
        if backdrop_buf and vim.api.nvim_buf_is_valid(backdrop_buf) then
          vim.api.nvim_buf_delete(backdrop_buf, { force = true })
        end
        backdrop_win, backdrop_buf = nil, nil
      end

      vim.api.nvim_create_autocmd('User', {
        group = group,
        pattern = 'MiniFilesExplorerOpen',
        callback = function()
          -- preview takes ~45% of the screen, like ranger
          mf.config.windows.width_preview = math.max(40, math.floor(vim.o.columns * 0.45))
          close_backdrop()
          backdrop_buf = vim.api.nvim_create_buf(false, true)
          vim.bo[backdrop_buf].bufhidden = 'wipe'
          backdrop_win = vim.api.nvim_open_win(backdrop_buf, false, {
            relative = 'editor',
            row = 0,
            col = 0,
            width = vim.o.columns,
            height = math.max(1, vim.o.lines - vim.o.cmdheight),
            style = 'minimal',
            focusable = false,
            zindex = 5, -- below mini.files windows
          })
          vim.wo[backdrop_win].winhighlight = 'Normal:Normal'
        end,
      })
      vim.api.nvim_create_autocmd('User', {
        group = group,
        pattern = 'MiniFilesExplorerClose',
        callback = close_backdrop,
      })

      -- keep the explorer windows opaque and fully inside the backdrop
      vim.api.nvim_create_autocmd('User', {
        group = group,
        pattern = 'MiniFilesWindowOpen',
        callback = function(args)
          vim.wo[args.data.win_id].winblend = 0
        end,
      })

      -- Hidden files: shown by default; `zh` toggles (ranger's key).
      local show_hidden = true
      local function filter_show() return true end
      local function filter_hide(fs_entry) return not vim.startswith(fs_entry.name, '.') end

      local function toggle_hidden()
        show_hidden = not show_hidden
        mf.refresh { content = { filter = show_hidden and filter_show or filter_hide } }
      end

      local function open_split(direction)
        return function()
          local entry = mf.get_fs_entry()
          if not entry or entry.fs_type ~= 'file' then return end
          local target = mf.get_explorer_state().target_window
          mf.close()
          if target and vim.api.nvim_win_is_valid(target) then vim.api.nvim_set_current_win(target) end
          vim.cmd(direction .. ' ' .. vim.fn.fnameescape(entry.path))
        end
      end

      vim.api.nvim_create_autocmd('User', {
        group = group,
        pattern = 'MiniFilesBufferCreate',
        callback = function(args)
          local buf = args.data.buf_id
          local function map(lhs, rhs, desc) vim.keymap.set('n', lhs, rhs, { buffer = buf, desc = 'Files: ' .. desc }) end
          map('<CR>', 'l', 'open / enter')
          map('zh', toggle_hidden, 'toggle hidden files')
          map('gh', function() mf.open(vim.uv.os_homedir(), false) end, 'go to home')
          map('gc', function() mf.open(vim.fn.getcwd(), false) end, 'go to cwd')
          map('<C-s>', open_split 'split', 'open in horizontal split')
          map('<C-v>', open_split 'vsplit', 'open in vertical split')
          map('<C-t>', open_split 'tabedit', 'open in new tab')
          map('<Esc>', mf.close, 'close')
        end,
      })
    end,
  },
}
