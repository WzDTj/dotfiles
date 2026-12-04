-- Headless Lua unit tests for rex/init.lua and rex/auto-im.lua
-- Run via: nvim --headless -u NONE -n -i NONE -l tests/test_rex.lua

local passed = 0
local failed = 0

local function assert_eq(expected, actual, msg)
  if expected == actual then
    passed = passed + 1
  else
    failed = failed + 1
    io.stderr:write(string.format("FAIL: %s (expected=%s, actual=%s)\n", msg, tostring(expected), tostring(actual)))
  end
end

local function assert_near(expected, actual, eps, msg)
  if type(actual) == "number" and math.abs(expected - actual) <= eps then
    passed = passed + 1
  else
    failed = failed + 1
    io.stderr:write(string.format("FAIL: %s (expected~=%s, actual=%s)\n", msg, tostring(expected), tostring(actual)))
  end
end

local function assert_true(cond, msg)
  assert_eq(true, not not cond, msg)
end

-- ---------------------------------------------------------------------------
-- 1. Test rex/init.lua with mocked rex runtime
-- ---------------------------------------------------------------------------
do
  local actions = {}
  local binds = {}
  local calls = {}
  local state = {
    blocks = {},
    view = {},
    cwd = "/tmp/project",
  }

  _G.rex = {
    action = function(spec)
      actions[spec.name] = spec
    end,
    bind = function(keys, action_name, args)
      binds[keys] = { action = action_name, args = args }
    end,
    sleep = function() end,
    exec = function() end,
    call = function(method, args)
      table.insert(calls, { method = method, args = args })
      if method == "session.list_blocks" then
        return { blocks = state.blocks }
      elseif method == "session.view" then
        return state.view
      elseif method == "block.method" and args.method == "process" then
        return { foreground = { cwd = state.cwd } }
      elseif method == "session.new_split" then
        return { block_ids = { "blk_new" }, split_ids = { "spl_new" } }
      elseif method == "session.new_layer" then
        return { block_ids = { "blk_float" } }
      end
      return {}
    end,
  }

  local chunk, err = loadfile("rex/init.lua")
  assert_true(chunk ~= nil, "rex/init.lua loads cleanly: " .. tostring(err))
  chunk()

  -- Registered actions and prefix keybinds
  assert_true(actions["toggle_lazygit"] ~= nil, "registers toggle_lazygit")
  assert_true(actions["toggle_file_manager"] ~= nil, "registers toggle_file_manager")
  assert_true(actions["toggle_fzf"] ~= nil, "registers toggle_fzf")
  assert_eq("toggle_lazygit", binds["ctrl+b>g"] and binds["ctrl+b>g"].action, "binds ctrl+b>g")
  assert_eq("toggle_file_manager", binds["ctrl+b>e"] and binds["ctrl+b>e"].action, "binds ctrl+b>e")
  assert_eq("toggle_fzf", binds["ctrl+b>f"] and binds["ctrl+b>f"].action, "binds ctrl+b>f")
  assert_eq("pane.send_key", binds["ctrl+b>ctrl+b"] and binds["ctrl+b>ctrl+b"].action, "binds ctrl+b passthrough")

  -- Opening lazygit on a single-pane window
  calls = {}
  state.blocks = {
    { block_id = "blk_main", window_id = "win_1", placement = "placed", label = "" },
  }
  state.view = {
    active_window_id = "win_1",
    windows = {
      {
        window_id = "win_1",
        focused_block_id = "blk_main",
        layers = {
          { kind = "tiled", layout = { block_id = "blk_main", rect = { 0, 0, 1.0, 1.0 } } },
        },
      },
    },
  }
  actions["toggle_lazygit"].run({ session_id = "sess_1", block_id = "blk_main" })
  local split_call = nil
  for _, c in ipairs(calls) do
    if c.method == "session.new_split" then
      split_call = c.args
    end
  end
  assert_true(split_call ~= nil, "toggle_lazygit invokes session.new_split")
  assert_eq("after", split_call.side, "lazygit opens on right edge (after)")
  assert_near(0.5, split_call.ratio, 0.001, "lazygit opens at 50% width")
  assert_eq("lazygit", split_call.layout.block.label, "lazygit pane labeled 'lazygit'")
  assert_eq("/tmp/project", split_call.layout.block.options.cwd, "lazygit inherits active cwd")

  -- Opening file_manager while lazygit is open avoids compressing lazygit (20% / 50% = 0.4)
  calls = {}
  state.blocks = {
    { block_id = "blk_main", window_id = "win_1", placement = "placed", label = "" },
    { block_id = "blk_lg", window_id = "win_1", placement = "placed", label = "lazygit" },
  }
  state.view = {
    active_window_id = "win_1",
    windows = {
      {
        window_id = "win_1",
        focused_block_id = "blk_main",
        layers = {
          {
            kind = "tiled",
            layout = {
              split = {
                split_id = "spl_top",
                direction = "horizontal",
                ratio = 0.5,
                before = { block_id = "blk_main", rect = { 0, 0, 0.5, 1.0 } },
                after = { block_id = "blk_lg", rect = { 0.5, 0, 0.5, 1.0 } },
              },
            },
          },
        },
      },
    },
  }
  actions["toggle_file_manager"].run({ session_id = "sess_1", block_id = "blk_main" })
  split_call = nil
  for _, c in ipairs(calls) do
    if c.method == "session.new_split" then
      split_call = c.args
    end
  end
  assert_true(split_call ~= nil, "toggle_file_manager invokes session.new_split")
  assert_eq("blk_main", split_call.anchor_id, "file_manager anchors inside left subtree when lazygit is open")
  assert_near(0.4, split_call.ratio, 0.001, "file_manager compensates ratio (0.2 / 0.5 = 0.4)")

  -- Toggling lazygit again closes it
  calls = {}
  actions["toggle_lazygit"].run({ session_id = "sess_1", block_id = "blk_main" })
  local close_call = nil
  for _, c in ipairs(calls) do
    if c.method == "block.close" then
      close_call = c.args
    end
  end
  assert_true(close_call ~= nil, "toggle_lazygit closes existing lazygit pane")
  assert_eq("blk_lg", close_call.block_id, "closes exact lazygit block_id")

  -- Opening floating fzf pane
  calls = {}
  actions["toggle_fzf"].run({ session_id = "sess_1", block_id = "blk_main" })
  local layer_call = nil
  for _, c in ipairs(calls) do
    if c.method == "session.new_layer" then
      layer_call = c.args
    end
  end
  assert_true(layer_call ~= nil, "toggle_fzf invokes session.new_layer")
  assert_eq("fzf", layer_call.layout.block.label, "fzf layer labeled 'fzf'")
  assert_near(0.8, layer_call.bounds[3], 0.001, "fzf width is 0.8")
end

-- ---------------------------------------------------------------------------
-- 2. Test rex/auto-im.lua with mocked rex event runtime
-- ---------------------------------------------------------------------------
do
  local handlers = {}
  local exec_count = 0
  local mock_view = {}
  local mock_fg = ""

  _G.rex = {
    on = function(event, fn)
      handlers[event] = fn
    end,
    exec = function()
      exec_count = exec_count + 1
    end,
    call = function(method)
      if method == "session.view" then
        return mock_view
      elseif method == "block.method" then
        return { foreground = { name = mock_fg } }
      end
      return {}
    end,
  }

  local chunk, err = loadfile("rex/auto-im.lua")
  assert_true(chunk ~= nil, "rex/auto-im.lua loads cleanly: " .. tostring(err))
  chunk()

  assert_true(handlers["session_view_changed"] ~= nil, "subscribes to session_view_changed")
  assert_true(handlers["terminal.process_changed"] ~= nil, "subscribes to terminal.process_changed")

  -- Focusing lazygit labeled pane triggers IM switch once
  mock_view = {
    active_window_id = "w1",
    windows = {
      {
        window_id = "w1",
        focused_block_id = "b_lg",
        layers = { { blocks = { { block_id = "b_lg", label = "lazygit" } } } },
      },
    },
  }
  handlers["session_view_changed"]({ session_id = "s1" })
  assert_eq(1, exec_count, "switches IM when focusing lazygit pane")

  -- Repeated event on same focused block does NOT re-trigger
  handlers["session_view_changed"]({ session_id = "s1" })
  assert_eq(1, exec_count, "does not re-trigger IM on same focused block")

  -- Focusing plain shell does not trigger; entering yazi foreground process triggers once
  mock_fg = "zsh"
  mock_view = {
    active_window_id = "w1",
    windows = {
      {
        window_id = "w1",
        focused_block_id = "b_sh",
        layers = { { blocks = { { block_id = "b_sh", label = "" } } } },
      },
    },
  }
  handlers["session_view_changed"]({ session_id = "s1" })
  assert_eq(1, exec_count, "does not switch IM on plain zsh pane")

  handlers["terminal.process_changed"]({ session_id = "s1", block_id = "b_sh" }, { foreground = { name = "yazi" } })
  assert_eq(2, exec_count, "switches IM when foreground transitions to yazi")

  -- Same foreground process event (e.g. cd inside yazi) does not re-trigger
  handlers["terminal.process_changed"]({ session_id = "s1", block_id = "b_sh" }, { foreground = { name = "yazi" } })
  assert_eq(2, exec_count, "ignores redundant yazi process_changed events")
end

print(string.format("LUA TESTS: passed=%d failed=%d", passed, failed))
if failed > 0 then
  os.exit(1)
end
