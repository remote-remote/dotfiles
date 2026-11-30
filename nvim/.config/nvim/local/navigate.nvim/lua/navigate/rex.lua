-- Rex backend. Calls the pane_focus_direction action defined in
-- ~/.config/rex/init.lua, which focuses without wrapping and reports whether
-- focus moved.
--
-- Talks to the Rex server socket instead of running `rex do`: endpoint security
-- makes each launch of the 95 MB rex binary cost ~110 ms, a socket exchange ~1 ms.
-- The control API is JSON over a WebSocket at /api/control (protocol
-- rex.control.v1), the same one the rex CLI uses. Each move connects afresh,
-- resolves $REX_BLOCK to its session, attaches, then runs the action.
local M = {}

local bit = require("bit")

local TIMEOUT_MS = 200

function M.in_session()
  return (vim.env.REX_BLOCK or "") ~= ""
end

local function socket_path()
  local server = vim.env.REX_SERVER
  if server and server:match("^unix://") then
    return (server:gsub("^unix://", ""):gsub("%%(%x%x)", function(h)
      return string.char(tonumber(h, 16))
    end))
  end
  return vim.env.HOME .. "/Library/Application Support/rex/server.sock"
end

-- Client frames must be masked (RFC 6455 5.3). One unfragmented text frame.
local function encode_frame(text)
  local len = #text
  local header
  if len < 126 then
    header = string.char(0x81, 0x80 + len)
  elseif len < 65536 then
    header = string.char(0x81, 0x80 + 126, math.floor(len / 256), len % 256)
  else
    error("rex: message too large")
  end
  local mask = { math.random(0, 255), math.random(0, 255), math.random(0, 255), math.random(0, 255) }
  local out = {}
  for i = 1, len do
    out[i] = string.char(bit.bxor(text:byte(i), mask[(i - 1) % 4 + 1]))
  end
  return header .. string.char(unpack(mask)) .. table.concat(out)
end

---Removes one complete server frame from the front of `buf`.
---@return integer|nil opcode, string|nil payload, string rest
local function decode_frame(buf)
  if #buf < 2 then
    return nil, nil, buf
  end
  local b1, b2 = buf:byte(1, 2)
  local len, offset = b2 % 128, 3
  if len == 126 then
    if #buf < 4 then
      return nil, nil, buf
    end
    len, offset = buf:byte(3) * 256 + buf:byte(4), 5
  elseif len == 127 then
    if #buf < 10 then
      return nil, nil, buf
    end
    len = 0
    for i = 3, 10 do
      len = len * 256 + buf:byte(i)
    end
    offset = 11
  end
  if #buf < offset + len - 1 then
    return nil, nil, buf
  end
  return b1 % 16, buf:sub(offset, offset + len - 1), buf:sub(offset + len)
end

---Opens a control connection. Returns a `request(method, payload)` function
---that returns the response payload or nil, error; and a `close` function.
local function connect()
  local pipe = vim.uv.new_pipe(false)
  if not pipe then
    return nil, "no pipe"
  end
  local buf, upgraded, closed, err = "", false, false, nil
  local messages = {}

  local function on_read(rerr, chunk)
    if rerr or not chunk then
      err, closed = err or rerr or "connection closed", true
      return
    end
    buf = buf .. chunk
    if not upgraded then
      local head_end = buf:find("\r\n\r\n", 1, true)
      if not head_end then
        return
      end
      if not buf:match("^HTTP/1%.1 101") then
        err, closed = "upgrade refused: " .. (buf:match("^[^\r]*") or ""), true
        return
      end
      upgraded, buf = true, buf:sub(head_end + 4)
    end
    while true do
      local opcode, payload, rest = decode_frame(buf)
      if not opcode then
        break
      end
      buf = rest
      -- Rex sends each message as one unfragmented text frame.
      if opcode == 0x1 then
        messages[#messages + 1] = payload
      elseif opcode == 0x8 then
        closed = true
      end
    end
  end

  pipe:connect(socket_path(), function(cerr)
    if cerr then
      err, closed = cerr, true
      return
    end
    pipe:write(table.concat({
      "GET /api/control HTTP/1.1",
      "Host: rex",
      "Connection: Upgrade",
      "Upgrade: websocket",
      "Sec-WebSocket-Version: 13",
      "Sec-WebSocket-Key: " .. vim.base64.encode(string.char(math.random(0, 255)):rep(16)),
      "Sec-WebSocket-Protocol: rex.control.v1",
      "",
      "",
    }, "\r\n"))
    pipe:write(encode_frame(vim.json.encode({
      type = "hello",
      client = { kind = "cli", platform = "macos", name = "navigate.nvim", version = "0" },
    })))
    pipe:read_start(on_read)
  end)

  local next_id = 0
  local function request(method, payload)
    next_id = next_id + 1
    local id = "nav-" .. next_id
    local sent = false
    local response
    local ok = vim.wait(TIMEOUT_MS, function()
      if closed then
        return true
      end
      if upgraded and not sent then
        pipe:write(encode_frame(vim.json.encode({ type = "request", id = id, method = method, payload = payload })))
        sent = true
      end
      while #messages > 0 do
        local dok, msg = pcall(vim.json.decode, table.remove(messages, 1))
        if dok and type(msg) == "table" and msg.type == "response" and msg.id == id then
          response = msg
          return true
        end
      end
      return false
    end, 1)
    if not response then
      return nil, err or (ok and "connection closed" or "timed out")
    end
    if response.error then
      return nil, ("%s: %s"):format(response.error.code or "error", response.error.message or "")
    end
    return response.payload or {}
  end

  local function close()
    if not pipe:is_closing() then
      pipe:close()
    end
  end

  return request, close
end

---Runs pane_focus_direction for this nvim's block.
---@return table|nil the action's result, or nil, error
local function focus_direction(side)
  local request, close = connect()
  if not request then
    return nil, close
  end
  local function run()
    local block = vim.env.REX_BLOCK
    local resolved, err = request("target.resolve", { kinds = { "session" }, queries = { block } })
    if not resolved then
      return nil, err
    end
    local target = resolved.results and resolved.results[1] and resolved.results[1].target
    local session_id = target and target.session_id
    if not session_id then
      return nil, "no session for " .. block
    end
    local _, aerr = request("session.attach", { session_id = session_id })
    if aerr then
      return nil, aerr
    end
    local reply, cerr = request("client.action", {
      action = "pane_focus_direction",
      args = { direction = side },
      session_id = session_id,
      block_id = block,
    })
    if not reply then
      return nil, cerr
    end
    return reply.result or {}
  end
  local result, err = run()
  close()
  return result, err
end

---Focuses the neighbouring Rex pane. Returns false only at the outer edge; a
---failed call notifies and stops the handoff.
function M.move(side)
  local result, err = focus_direction(side)
  if not result then
    vim.notify(("rex pane_focus_direction failed: %s"):format(err), vim.log.levels.WARN)
    return true
  end
  return result.moved ~= false
end

return M
