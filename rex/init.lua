local SHELL_FLAVOR = "com.superlogical.terminal.shell"
local TERMINAL_PROCESS_METHOD = "process"
local TERMINAL_PWD_METHOD = "pwd"

local FILE_MANAGER_LABEL = "file_manager"
local LAZYGIT_LABEL = "lazygit"
local FILE_MANAGER_WIDTH = 0.20
local LAZYGIT_WIDTH = 0.50

local function url_decode(str)
  return (str:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local function parse_pwd(raw)
  if type(raw) ~= "string" or raw == "" then
    return nil
  end
  if raw:sub(1, 7) == "file://" then
    local path = raw:match("^file://[^/]*(/.*)$")
    if path then
      return url_decode(path)
    end
    return nil
  end
  return raw
end

local function get_block_cwd(session_id, block_id)
  if not session_id or not block_id or block_id == "" then
    return nil
  end

  local proc = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = TERMINAL_PROCESS_METHOD,
  })
  if type(proc) == "table" then
    if type(proc.foreground) == "table" and type(proc.foreground.cwd) == "string" and proc.foreground.cwd ~= "" then
      return proc.foreground.cwd
    end
    if type(proc.ancestors) == "table" then
      for _, anc in ipairs(proc.ancestors) do
        if type(anc) == "table" and type(anc.cwd) == "string" and anc.cwd ~= "" then
          return anc.cwd
        end
      end
    end
    if type(proc.child) == "table" and type(proc.child.cwd) == "string" and proc.child.cwd ~= "" then
      return proc.child.cwd
    end
  end

  local pwd_res = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = TERMINAL_PWD_METHOD,
  })
  if type(pwd_res) == "table" then
    return parse_pwd(pwd_res.pwd)
  end

  return nil
end

local function find_tiled_layout(view, window_id)
  if type(view) ~= "table" or type(view.windows) ~= "table" then
    return nil
  end
  for _, win in ipairs(view.windows) do
    if win.window_id == window_id and type(win.layers) == "table" then
      for _, layer in ipairs(win.layers) do
        if layer.kind == "tiled" and type(layer.layout) == "table" then
          return layer.layout
        end
      end
    end
  end
  return nil
end

local function node_anchor_id(node)
  if type(node) ~= "table" then
    return nil
  end
  if type(node.split) == "table" and type(node.split.split_id) == "string" then
    return node.split.split_id
  end
  if type(node.block_id) == "string" then
    return node.block_id
  end
  return nil
end

local function first_leaf_block_id(node)
  if type(node) ~= "table" then
    return nil
  end
  if type(node.block_id) == "string" then
    return node.block_id
  end
  if type(node.split) == "table" then
    return first_leaf_block_id(node.split.before) or first_leaf_block_id(node.split.after)
  end
  return nil
end

local function node_width(node)
  if type(node) == "table" and type(node.rect) == "table" and type(node.rect[3]) == "number" then
    return node.rect[3]
  end
  return nil
end

local function resolve_window_context(session_id, ctx_block_id, target_label)
  local listed = rex.call("session.list_blocks", { session_id = session_id })
  if type(listed) ~= "table" or type(listed.blocks) ~= "table" then
    return nil, ctx_block_id, nil, nil, {}
  end

  local view = rex.call("session.view", { session_id = session_id })
  local current_block_id = ctx_block_id
  local current_window_id = nil

  if current_block_id and current_block_id ~= "" then
    for _, b in ipairs(listed.blocks) do
      if b.block_id == current_block_id and b.placement == "placed" then
        current_window_id = b.window_id
        break
      end
    end
  end

  if not current_window_id and type(view) == "table" and type(view.active_window_id) == "string" then
    current_window_id = view.active_window_id
    if (not current_block_id or current_block_id == "") and type(view.windows) == "table" then
      for _, win in ipairs(view.windows) do
        if win.window_id == current_window_id and type(win.focused_block_id) == "string" then
          current_block_id = win.focused_block_id
          break
        end
      end
    end
  end

  if not current_window_id then
    return nil, current_block_id, nil, nil, {}
  end

  local labeled_blocks = {}
  for _, b in ipairs(listed.blocks) do
    if b.placement == "placed" and b.window_id == current_window_id and type(b.label) == "string" and b.label ~= "" then
      if not labeled_blocks[b.label] then
        labeled_blocks[b.label] = b.block_id
      end
    end
  end

  local tiled_layout = find_tiled_layout(view, current_window_id)
  return current_window_id, current_block_id, labeled_blocks[target_label], tiled_layout, labeled_blocks
end

local function compute_split_placement(tiled_layout, side, target_width, labeled_blocks)
  local top_anchor = node_anchor_id(tiled_layout)
  local default_ratio = side == "before" and target_width or (1 - target_width)

  if type(tiled_layout) ~= "table" or type(tiled_layout.split) ~= "table" then
    return top_anchor, tiled_layout, default_ratio
  end

  local top_split = tiled_layout.split
  if top_split.direction ~= "horizontal" then
    return top_anchor, tiled_layout, default_ratio
  end

  -- Avoid compressing an already-open opposite edge sidebar when opening the second one.
  if side == "before" then
    local lg_id = labeled_blocks[LAZYGIT_LABEL]
    if lg_id and type(top_split.after) == "table" and top_split.after.block_id == lg_id then
      local before_w = node_width(top_split.before)
      local before_anchor = node_anchor_id(top_split.before)
      if before_anchor and before_w and before_w > target_width + 0.02 then
        return before_anchor, top_split.before, target_width / before_w
      end
    end
  elseif side == "after" then
    local fm_id = labeled_blocks[FILE_MANAGER_LABEL]
    if fm_id and type(top_split.before) == "table" and top_split.before.block_id == fm_id then
      local after_w = node_width(top_split.after)
      local after_anchor = node_anchor_id(top_split.after)
      if after_anchor and after_w and after_w > target_width + 0.02 then
        return after_anchor, top_split.after, (after_w - target_width) / after_w
      end
    end
  end

  return top_anchor, tiled_layout, default_ratio
end

local function find_split_ratio_by_id(node, target_split_id)
  if type(node) ~= "table" or type(node.split) ~= "table" then
    return nil
  end
  if node.split.split_id == target_split_id then
    return node.split.ratio
  end
  return find_split_ratio_by_id(node.split.before, target_split_id)
    or find_split_ratio_by_id(node.split.after, target_split_id)
end

-- Workaround for Rex.app snapshot bug: on initial attachment of a newly created split,
-- Rex.app may reset its ratio back to 0.5 right after session.new_split returns.
local function enforce_split_ratio(session_id, window_id, split_id, before_id, after_id, target_ratio)
  if not session_id or not window_id or not split_id or not before_id or not after_id then
    return
  end
  if math.abs(target_ratio - 0.5) < 0.001 then
    return
  end

  local fixed = 0
  for _ = 1, 8 do
    if type(rex.sleep) == "function" then
      rex.sleep(0.15)
    else
      rex.exec({ "/bin/sleep", "0.15" })
    end
    local view = rex.call("session.view", { session_id = session_id })
    local tiled_layout = find_tiled_layout(view, window_id)
    local cur_ratio = find_split_ratio_by_id(tiled_layout, split_id)
    if cur_ratio and math.abs(cur_ratio - target_ratio) > 0.01 then
      rex.call("session.resize_pane", {
        session_id = session_id,
        direction = "horizontal",
        before_block_id = before_id,
        after_block_id = after_id,
        ratio = target_ratio,
      })
      fixed = fixed + 1
    elseif fixed > 0 then
      return
    end
  end
end

local function restore_remaining_sidebar_width(session_id, window_id, remaining_label, remaining_side, target_width)
  local view = rex.call("session.view", { session_id = session_id })
  local tiled_layout = find_tiled_layout(view, window_id)
  if type(tiled_layout) ~= "table" or type(tiled_layout.split) ~= "table" then
    return
  end

  local listed = rex.call("session.list_blocks", { session_id = session_id })
  if type(listed) ~= "table" or type(listed.blocks) ~= "table" then
    return
  end

  local remaining_id = nil
  for _, b in ipairs(listed.blocks) do
    if b.placement == "placed" and b.window_id == window_id and b.label == remaining_label then
      remaining_id = b.block_id
      break
    end
  end
  if not remaining_id then
    return
  end

  local top_split = tiled_layout.split
  if top_split.direction ~= "horizontal" then
    return
  end

  if remaining_side == "before" and type(top_split.before) == "table" and top_split.before.block_id == remaining_id then
    local other_leaf = first_leaf_block_id(top_split.after)
    if other_leaf then
      rex.call("session.resize_pane", {
        session_id = session_id,
        direction = "horizontal",
        before_block_id = remaining_id,
        after_block_id = other_leaf,
        ratio = target_width,
      })
    end
  elseif remaining_side == "after" and type(top_split.after) == "table" and top_split.after.block_id == remaining_id then
    local other_leaf = first_leaf_block_id(top_split.before)
    if other_leaf then
      rex.call("session.resize_pane", {
        session_id = session_id,
        direction = "horizontal",
        before_block_id = other_leaf,
        after_block_id = remaining_id,
        ratio = 1 - target_width,
      })
    end
  end
end

local function toggle_tool_pane(ctx, spec)
  local session_id = ctx and ctx.session_id
  if not session_id or session_id == "" then
    return
  end

  local current_window_id, current_block_id, existing_block_id, tiled_layout, labeled_blocks =
    resolve_window_context(session_id, ctx.block_id, spec.label)

  if existing_block_id then
    rex.call("block.close", {
      session_id = session_id,
      block_id = existing_block_id,
    })
    if current_window_id then
      if spec.label == FILE_MANAGER_LABEL and labeled_blocks[LAZYGIT_LABEL] then
        restore_remaining_sidebar_width(session_id, current_window_id, LAZYGIT_LABEL, "after", LAZYGIT_WIDTH)
      elseif spec.label == LAZYGIT_LABEL and labeled_blocks[FILE_MANAGER_LABEL] then
        restore_remaining_sidebar_width(session_id, current_window_id, FILE_MANAGER_LABEL, "before", FILE_MANAGER_WIDTH)
      end
    end
    return
  end

  local cwd = get_block_cwd(session_id, current_block_id)
  local options = {
    command = spec.command,
    path_prepend = { "/opt/homebrew/bin", "/usr/local/bin" },
    exit = {
      on_completion = true,
    },
  }
  if spec.shell then
    options.shell = spec.shell
  end
  if spec.shell ~= "none" and spec.interactive ~= false then
    options.interactive = true
  end
  if cwd then
    options.cwd = cwd
  end

  local side = spec.side or "after"
  local target_width = spec.width or 0.5
  local anchor_id, anchor_node, ratio = compute_split_placement(tiled_layout, side, target_width, labeled_blocks)
  local peer_leaf = first_leaf_block_id(anchor_node) or current_block_id
  anchor_id = anchor_id or current_block_id

  local split_args = {
    session_id = session_id,
    direction = spec.direction or "horizontal",
    side = side,
    ratio = ratio,
    focus = true,
    layout = {
      block = {
        flavor = SHELL_FLAVOR,
        label = spec.label,
        options = options,
      },
    },
  }
  if anchor_id and anchor_id ~= "" then
    split_args.anchor_id = anchor_id
  end

  local res = rex.call("session.new_split", split_args)
  if type(res) == "table" and type(res.block_ids) == "table" and type(res.split_ids) == "table" then
    local new_block_id = res.block_ids[1]
    local new_split_id = res.split_ids[1]
    local before_id = (side == "before") and new_block_id or peer_leaf
    local after_id = (side == "before") and peer_leaf or new_block_id
    return enforce_split_ratio(session_id, current_window_id, new_split_id, before_id, after_id, ratio)
  end
end

local function toggle_floating_pane(ctx, spec)
  local session_id = ctx and ctx.session_id
  if not session_id or session_id == "" then
    return
  end

  local current_window_id, current_block_id, existing_block_id =
    resolve_window_context(session_id, ctx.block_id, spec.label)

  if existing_block_id then
    rex.call("block.close", {
      session_id = session_id,
      block_id = existing_block_id,
    })
    return
  end

  local cwd = get_block_cwd(session_id, current_block_id)
  local options = {
    command = spec.command,
    path_prepend = { "/opt/homebrew/bin", "/usr/local/bin" },
    exit = {
      on_completion = true,
    },
  }
  if spec.shell then
    options.shell = spec.shell
  end
  if spec.shell ~= "none" and spec.interactive ~= false then
    options.interactive = true
  end
  if cwd then
    options.cwd = cwd
  end

  local layer_args = {
    session_id = session_id,
    bounds = spec.bounds or { 0.1, 0.1, 0.8, 0.8 },
    focus = true,
    layout = {
      block = {
        flavor = SHELL_FLAVOR,
        label = spec.label,
        options = options,
      },
    },
  }
  if current_window_id and current_window_id ~= "" then
    layer_args.window_id = current_window_id
  end

  rex.call("session.new_layer", layer_args)
end

rex.action({
  name = "toggle_lazygit",
  title = "Toggle Lazygit Pane",
  run = function(ctx)
    toggle_tool_pane(ctx, {
      label = LAZYGIT_LABEL,
      command = { "lazygit" },
      direction = "horizontal",
      side = "after",
      width = LAZYGIT_WIDTH,
    })
  end,
})

rex.action({
  name = "toggle_file_manager",
  title = "Toggle File Manager Pane",
  run = function(ctx)
    return toggle_tool_pane(ctx, {
      label = FILE_MANAGER_LABEL,
      shell = "none",
      interactive = false,
      command = {
        "/bin/zsh",
        "-ilc",
        'export YAZI_CONFIG_HOME="$HOME/.config/yazi-sidebar"; eval "${FILE_MANAGER:-yazi}"',
      },
      direction = "horizontal",
      side = "before",
      width = FILE_MANAGER_WIDTH,
    })
  end,
})

rex.action({
  name = "toggle_fzf",
  title = "Toggle FZF File Picker",
  run = function(ctx)
    toggle_floating_pane(ctx, {
      label = "fzf",
      command = { "sh", "-c", 'exec "$HOME/.local/bin/rex-fzf-copy.sh"' },
      bounds = { 0.1, 0.1, 0.8, 0.8 },
    })
  end,
})

local PREFIX = "ctrl+b"

rex.bind(PREFIX .. ">g", "toggle_lazygit")
rex.bind(PREFIX .. ">e", "toggle_file_manager")
rex.bind(PREFIX .. ">f", "toggle_fzf")
rex.bind(PREFIX .. ">" .. PREFIX, "pane.send_key", { key = PREFIX })
