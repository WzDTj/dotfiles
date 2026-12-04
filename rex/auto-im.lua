-- Rex event listener: auto-switch macOS input method to English (ABC)
-- when focusing or entering TUI tools (lazygit / yazi / fzf) inside Rex.
--
-- Run via: rex do ~/.config/rex/auto-im.lua --all
-- Managed by LaunchAgent: ~/Library/LaunchAgents/com.jindantong.rex-auto-im.plist
-- Keep separate from rex/init.lua until `rex config check` accepts `rex.on` in init.lua.

local ENGLISH_IM = "com.apple.keylayout.ABC"
local MACISM = "/opt/homebrew/bin/macism"

local TARGET_LABELS = {
  lazygit = true,
  file_manager = true,
  fzf = true,
}

local TARGET_PROCESSES = {
  lazygit = true,
  yazi = true,
  fzf = true,
}

local last_focused_block = {} -- session_id -> block_id
local last_block_fg = {}      -- block_id -> foreground process name

local function switch_to_english_if_rex_frontmost()
  rex.exec({
    "/bin/sh",
    "-c",
    'lsappinfo info -only name "$(lsappinfo front)" 2>/dev/null | grep -q \'"Rex"\' && '
      .. MACISM
      .. " "
      .. ENGLISH_IM
      .. " >/dev/null 2>&1 || true",
  })
end

local function inspect_active_focus(session_id)
  if not session_id or session_id == "" then
    return nil, nil
  end

  local view = rex.call("session.view", { session_id = session_id })
  if type(view) ~= "table" or type(view.active_window_id) ~= "string" or type(view.windows) ~= "table" then
    return nil, nil
  end

  for _, win in ipairs(view.windows) do
    if win.window_id == view.active_window_id then
      local focused_id = win.focused_block_id
      local label = nil
      if focused_id and type(win.layers) == "table" then
        for _, layer in ipairs(win.layers) do
          if type(layer.blocks) == "table" then
            for _, b in ipairs(layer.blocks) do
              if b.block_id == focused_id then
                label = b.label
                break
              end
            end
          end
          if label ~= nil then
            break
          end
        end
      end
      return focused_id, label
    end
  end

  return nil, nil
end

local function get_block_foreground_name(session_id, block_id)
  if not session_id or not block_id or block_id == "" then
    return ""
  end

  local proc = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "process",
  })
  if type(proc) == "table" and type(proc.foreground) == "table" and type(proc.foreground.name) == "string" then
    return proc.foreground.name
  end
  return ""
end

local function handle_focus_change(session_id)
  local focused_id, label = inspect_active_focus(session_id)
  if not focused_id or focused_id == "" then
    return
  end

  if last_focused_block[session_id] == focused_id then
    return
  end
  last_focused_block[session_id] = focused_id

  if label and TARGET_LABELS[label] then
    switch_to_english_if_rex_frontmost()
    return
  end

  local fg_name = last_block_fg[focused_id]
  if fg_name == nil then
    fg_name = get_block_foreground_name(session_id, focused_id)
    last_block_fg[focused_id] = fg_name
  end

  if TARGET_PROCESSES[fg_name] then
    switch_to_english_if_rex_frontmost()
  end
end

rex.on("session_view_changed", function(ctx)
  if ctx and ctx.session_id then
    handle_focus_change(ctx.session_id)
  end
end)

rex.on("active_window_changed", function(ctx)
  if ctx and ctx.session_id then
    handle_focus_change(ctx.session_id)
  end
end)

rex.on("terminal.process_changed", function(ctx, ev)
  if not ctx or not ctx.session_id or not ctx.block_id then
    return
  end

  local fg_name = ""
  if type(ev) == "table" and type(ev.foreground) == "table" and type(ev.foreground.name) == "string" then
    fg_name = ev.foreground.name
  end

  local prev_fg = last_block_fg[ctx.block_id]
  last_block_fg[ctx.block_id] = fg_name

  -- Only react to actual foreground process transitions (not directory changes within yazi).
  if fg_name == prev_fg or not TARGET_PROCESSES[fg_name] then
    return
  end

  local focused_id = last_focused_block[ctx.session_id]
  if not focused_id then
    focused_id = inspect_active_focus(ctx.session_id)
    if focused_id then
      last_focused_block[ctx.session_id] = focused_id
    end
  end

  if focused_id == ctx.block_id then
    switch_to_english_if_rex_frontmost()
  end
end)

rex.on("block_closed", function(_, ev)
  if type(ev) == "table" and type(ev.block_id) == "string" then
    last_block_fg[ev.block_id] = nil
  end
end)

rex.on("session_destroyed", function(ctx)
  if ctx and ctx.session_id then
    last_focused_block[ctx.session_id] = nil
  end
end)
