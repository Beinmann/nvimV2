-- Command palette: one fuzzy Telescope picker over curated actions,
-- Ex commands and normal-mode keymaps (that have a desc). Editor-only.
local M = {}

local function builtin(name, opts)
  return function() require('telescope.builtin')[name](opts) end
end

-- Curated actions, shown first. Each one mirrors something that exists in the config.
local function actions()
  local list = {
    { 'Find files', builtin('find_files'), '<leader>sf' },
    { 'Find git files', builtin('git_files'), '<leader>pp' },
    { 'Live grep', builtin('live_grep'), '<leader>sg' },
    { 'Recent files', builtin('oldfiles'), '<leader>?' },
    { 'Buffers', builtin('buffers'), '<leader><space>' },
    { 'Help tags', builtin('help_tags'), '<leader>sh' },
    { 'Diagnostics', builtin('diagnostics'), '<leader>sd' },
    { 'File explorer (mini.files)', function() vim.cmd.normal(vim.keycode('<leader>pv')) end, '<leader>pv' },
    { 'LSP: rename symbol', function() vim.cmd.normal(vim.keycode('<leader>rn')) end, '<leader>rn' },
    { 'LSP: code action', function() vim.lsp.buf.code_action() end, '<leader>ca' },
    { 'LSP: goto definition', builtin('lsp_definitions'), 'gd' },
    { 'LSP: references', builtin('lsp_references'), 'gr' },
    { 'LSP: document symbols', builtin('lsp_document_symbols'), '<leader>ds' },
    { 'Git: status (changed files)', builtin('git_status') },
    { 'Git: commits', builtin('git_commits') },
    { 'Git: branches', builtin('git_branches') },
    { 'Save file', function() vim.cmd.write() end, '<C-s>' },
  }
  local ok, harpoon = pcall(require, 'harpoon')
  if ok then
    list[#list + 1] = { 'Harpoon: add file', function() harpoon:list():add() end, '<leader>a' }
    list[#list + 1] = { 'Harpoon: menu', function() harpoon.ui:toggle_quick_menu(harpoon:list()) end, '<leader>he' }
  end
  return list
end

--- Build the entry list: { kind, text, run }.
function M.entries()
  local out = {}
  for _, a in ipairs(actions()) do
    local text = 'Action   ' .. a[1] .. (a[3] and ('   [' .. a[3] .. ']') or '')
    out[#out + 1] = { kind = 'action', text = text, run = a[2] }
  end

  local user = vim.api.nvim_get_commands({})
  for _, name in ipairs(vim.fn.getcompletion('', 'command')) do
    local def = user[name]
    local noargs = def and def.nargs == '0'
    out[#out + 1] = {
      kind = 'command',
      text = 'Command  :' .. name .. (def and def.definition ~= '' and ('   ' .. def.definition) or ''),
      run = function()
        if noargs then
          vim.cmd(name)
        else -- needs (or may take) arguments: prefill the command line
          vim.api.nvim_feedkeys(':' .. name .. ' ', 'n', false)
        end
      end,
    }
  end

  local maps = vim.api.nvim_get_keymap('n')
  vim.list_extend(maps, vim.api.nvim_buf_get_keymap(0, 'n'))
  for _, m in ipairs(maps) do
    if m.desc and not m.lhs:find('^<Plug>') then
      local lhs = m.lhs:gsub('^ ', '<leader>')
      out[#out + 1] = {
        kind = 'keymap',
        text = 'Keymap   ' .. lhs .. '   ' .. m.desc,
        run = function()
          local keys = vim.api.nvim_replace_termcodes(m.lhs, true, false, true)
          vim.api.nvim_feedkeys(keys, 'm', false)
        end,
      }
    end
  end
  return out
end

function M.open(opts)
  local pickers = require('telescope.pickers')
  local finders = require('telescope.finders')
  local conf = require('telescope.config').values
  local actions_mod = require('telescope.actions')
  local state = require('telescope.actions.state')
  opts = opts or require('telescope.themes').get_dropdown({ previewer = false })

  pickers
    .new(opts, {
      prompt_title = 'Command palette',
      finder = finders.new_table({
        results = M.entries(),
        entry_maker = function(e) return { value = e, display = e.text, ordinal = e.text } end,
      }),
      sorter = conf.generic_sorter(opts),
      attach_mappings = function(bufnr)
        actions_mod.select_default:replace(function()
          local sel = state.get_selected_entry()
          actions_mod.close(bufnr)
          if sel then vim.schedule(sel.value.run) end
        end)
        return true
      end,
    })
    :find()
end

vim.keymap.set('n', '<leader>pc', function() M.open() end, { desc = '[P]alette: [C]ommand palette' })

return M
