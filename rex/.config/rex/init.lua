-- Migrated from ~/.config/tmux/tmux.conf and ~/.config/herdr/config.toml (prefix ctrl+a).

-- tmux
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("ctrl+a>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+a>-", "pane.split", { direction = "down" })
-- tmux and Herdr close the tab along with its last pane; Rex's pane.close doesn't.
rex.action{
  name = "close_pane_or_tab",
  title = "Close Pane (or Tab if Last)",
  run = function(ctx)
    local view, err = rex.session.view{}
    if view == nil then error(err, 0) end
    for _, w in ipairs(view.windows) do
      local count, here = 0, false
      for _, layer in ipairs(w.layers) do
        for _, b in ipairs(layer.blocks) do
          count = count + 1
          if b.block_id == ctx.block_id then here = true end
        end
      end
      if here then
        rex.client.queue(count == 1 and "client.tab.close" or "pane.close", {})
        return
      end
    end
    rex.client.queue("pane.close", {})
  end,
}
rex.bind("ctrl+a>x", "close_pane_or_tab")
rex.bind("ctrl+a>l", "client.tab.next")
rex.bind("ctrl+a>h", "client.tab.previous")
rex.bind("ctrl+a>shift+t", "client.tab.rename")

-- Herdr
rex.bind("ctrl+a>shift+s", "client.settings")
rex.bind("ctrl+a>shift+r", "client.config.reload")
rex.bind("ctrl+a>w", "session.switch")
rex.bind("ctrl+a>s", "session.switch")
rex.bind("ctrl+alt+k", "session.previous")
rex.bind("ctrl+alt+j", "session.next")
rex.bind("ctrl+a>c", "client.tab.new")
rex.bind("ctrl+a>z", "pane.zoom")
rex.bind("ctrl+a>shift+b", "client.sidebar.toggle")

-- ctrl+hjkl as in tmux.conf:62-65 and herdr-nav: vim gets the key (navigate.nvim
-- handles it), otherwise focus the neighbouring pane, or AeroSpace at the edge.
local nav_keys = { left = "ctrl+h", down = "ctrl+j", up = "ctrl+k", right = "ctrl+l" }

local function is_vim(name)
  name = (name or ""):lower():gsub("^.*/", "")
  for _, p in ipairs({ "^g?l?n?vim?x?$", "^g?l?n?vim?x?diff$", "^g?view$" }) do
    if name:match(p) then return true end
  end
  return false
end

-- Also called by navigate.nvim's Rex backend (`rex do pane_focus_direction`)
-- when nvim reaches its own edge. moved = false means Rex is at its edge too.
rex.action{
  name = "pane_focus_direction",
  title = "Focus Pane Without Wrapping",
  args = { direction = "string" },
  run = function(ctx, args)
    local before = rex.session.view{}
    local after = rex.session.focus_direction{ direction = args.direction, wrap = false }
    return { moved = not (before and after and after.revision == before.revision) }
  end,
}

rex.action{
  name = "pane_nav",
  title = "Navigate Pane (vim-aware)",
  args = { direction = "string" },
  run = function(ctx, args)
    local dir = args.direction
    local proc = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
    local fg = proc and proc.foreground
    if fg and (is_vim(fg.argv0) or is_vim(fg.path)) then
      rex.client.queue("pane.send_key", { key = nav_keys[dir] })
      return
    end
    local r = rex.invoke("pane_focus_direction", { direction = dir })
    if r and r.moved == false then
      rex.exec({ "/opt/homebrew/bin/aerospace", "focus", dir }, { timeout = 5 })
    end
  end,
}
rex.bind("ctrl+h", "pane_nav", { direction = "left" })
rex.bind("ctrl+j", "pane_nav", { direction = "down" })
rex.bind("ctrl+k", "pane_nav", { direction = "up" })
rex.bind("ctrl+l", "pane_nav", { direction = "right" })


-- LazyGit in a popup, as tmux.conf's `bind g` and herdr's prefix+g.
local function pane_dir(block_id)
  local pwd = rex.block.call("com.superlogical.terminal", "pwd", { block_id = block_id })
  local url = pwd and pwd.pwd
  if url and url ~= "" then
    local path = url:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(h)
      return string.char(tonumber(h, 16))
    end)
    return path
  end
  local proc = rex.block.call("com.superlogical.terminal", "process", { block_id = block_id })
  return proc and proc.foreground and proc.foreground.cwd or ""
end

-- The bin dir of nvm's default Node, so Node-based git hooks run in lazygit.
-- Handles a default alias that names a version, such as 24.22.1 or v24.22.1.
local function nvm_default_bin()
  local nvm_dir = os.getenv("NVM_DIR") or (os.getenv("HOME") .. "/.nvm")
  local f = io.open(nvm_dir .. "/alias/default")
  if f == nil then return nil end
  local version = (f:read("*l") or ""):gsub("%s+", ""):gsub("^v", "")
  f:close()
  local bin = nvm_dir .. "/versions/node/v" .. version .. "/bin"
  local node = io.open(bin .. "/node")
  if node == nil then return nil end
  node:close()
  return bin
end

-- An 80% floating pane running command. The layer closes itself when the
-- command exits.
local function popup(ctx, label, command, options)
  options = options or {}
  local _, err = rex.call("session.new_layer", {
    session_id = ctx.session_id,
    bounds = { 0.1, 0.1, 0.8, 0.8 },
    focus = true,
    layout = rex.layout.block{
      flavor = "com.superlogical.terminal.shell",
      label = label,
      -- The tools popups run are on the PATH that ~/.zshrc sets, but an
      -- interactive shell spends ~1.5 s in nvm and compinit. A login shell
      -- (~20 ms) still sets EDITOR, and path_prepend supplies those dirs.
      options = {
        cwd = options.cwd or pane_dir(ctx.block_id),
        command = command,
        env = options.env,
        path_prepend = {
          os.getenv("HOME") .. "/.local/bin",
          os.getenv("HOME") .. "/.nix-profile/bin",
          "/nix/var/nix/profiles/default/bin",
          nvm_default_bin(),
        },
      },
    },
  })
  if err then error(err, 0) end
end

rex.action{
  name = "lazygit_popup",
  title = "LazyGit",
  run = function(ctx) popup(ctx, "lazygit", { "lazygit" }) end,
}
rex.bind("ctrl+a>g", "lazygit_popup")

-- fzf pickers from ~/.local/bin, as herdr-picker and tmux-picker.
-- REX_PICKER_CLIENT lets their `session.select` reach the app that opened them.
-- REX_CLIENT would do that too, but every rex call in the script would then
-- target that client.
local function picker_env(ctx)
  return { REX_PICKER_CLIENT = ctx.client_id, REX_PICKER_SESSION = ctx.session_id }
end

-- Live sessions, then the directories sessionizer-dirs offers. Picking a
-- directory builds its session with rex-sessionizer.
rex.action{
  name = "session_picker",
  title = "Pick Session or Project…",
  run = function(ctx)
    popup(ctx, "sessions", { "rex-picker" }, { cwd = os.getenv("HOME"), env = picker_env(ctx) })
  end,
}
rex.bind("ctrl+a>f", "session_picker")

-- The sidebar's activity view as a popup, so the sidebar can keep its tabs.
rex.action{
  name = "activity_popup",
  title = "Agent Activity…",
  run = function(ctx)
    popup(ctx, "activity", { "rex-activity" }, { cwd = os.getenv("HOME"), env = picker_env(ctx) })
  end,
}
rex.bind("ctrl+a>b", "activity_popup")

-- Fonts and themes are Rex app settings, not init.lua settings. Run this from
-- the command palette to match kitty (kitty.conf font, kitty-themes vague.conf).
rex.action{
  name = "apply_kitty_look",
  title = "Apply Kitty Theme and Font",
  run = function()
    rex.client.queue("client.theme.import", { path = os.getenv("HOME") .. "/.config/rex/themes/vague" })
    rex.client.queue("client.setting.terminal.typography.font", { value = "MonaspiceKr Nerd Font Mono" })
    rex.client.queue("client.setting.terminal.typography.size", { value = 14 })
  end,
}
