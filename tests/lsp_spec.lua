---@diagnostic disable: undefined-field

local lsp = require 'neocrush.lsp'

describe('cursor sync', function()
  local original_start, original_executable, original_defer
  local buffers, pending, notifications
  local source

  before_each(function()
    original_start = vim.lsp.start
    original_executable = vim.fn.executable
    original_defer = vim.defer_fn
    buffers, pending, notifications = {}, {}, {}
    vim.fn.executable = function()
      return 1
    end
    vim.defer_fn = function(callback)
      local timer = { stopped = false }
      function timer:stop()
        self.stopped = true
      end
      table.insert(pending, { callback = callback, timer = timer })
      return timer
    end
    source = vim.api.nvim_create_buf(true, false)
    table.insert(buffers, source)
    vim.api.nvim_buf_set_name(source, '/tmp/neocrush-cursor-source.lua')
    vim.api.nvim_buf_set_lines(source, 0, -1, false, { 'first line', 'second line', 'third line' })
    vim.api.nvim_set_current_buf(source)
    vim.lsp.start = function(config)
      config.on_attach({
        notify = function(_, method, params)
          table.insert(notifications, { method = method, params = params })
        end,
      }, source)
      return 1
    end
    lsp.start_lsp()
  end)

  after_each(function()
    vim.lsp.start = original_start
    vim.fn.executable = original_executable
    vim.defer_fn = original_defer
    for _, buffer in ipairs(buffers) do
      if vim.api.nvim_buf_is_valid(buffer) then
        vim.api.nvim_buf_delete(buffer, { force = true })
      end
    end
  end)

  local function move_cursor(position)
    vim.api.nvim_win_set_cursor(0, position)
    vim.api.nvim_exec_autocmds('CursorMoved', { buffer = source })
  end

  local function flush()
    for _, entry in ipairs(pending) do
      if not entry.timer.stopped then
        entry.callback()
      end
    end
  end

  it('keeps the source position when the current buffer changes before delivery', function()
    move_cursor { 2, 4 }
    local other = vim.api.nvim_create_buf(true, false)
    table.insert(buffers, other)
    vim.api.nvim_set_current_buf(other)
    flush()
    assert.are.same({
      {
        method = 'crush/cursorMoved',
        params = {
          textDocument = { uri = vim.uri_from_bufnr(source) },
          position = { line = 1, character = 4 },
        },
      },
    }, notifications)
  end)

  it('debounces repeated movement to the latest position', function()
    move_cursor { 1, 1 }
    move_cursor { 3, 2 }
    flush()
    assert.are.equal(1, #notifications)
    assert.are.same({ line = 2, character = 2 }, notifications[1].params.position)
  end)

  it('cancels pending delivery when the source buffer is deleted', function()
    move_cursor { 2, 4 }
    vim.api.nvim_buf_delete(source, { force = true })
    flush()
    assert.are.same({}, notifications)
  end)
end)
