local nextLayout = { dwindle = "scrolling", scrolling = "monocle", monocle = "dwindle" }
local stateHome = os.getenv("XDG_STATE_HOME")
if not stateHome or stateHome == "" then
  stateHome = os.getenv("HOME") .. "/.local/state"
end
local stateFile = stateHome .. "/desktop-shell/preferences/workspace-layouts"
local layouts = {}

local function apply(workspace, layout)
  hl.workspace_rule({ workspace = workspace, layout = layout })
end

-- Hyprland re-runs the config on reload. Register saved rules even for
-- workspaces that do not exist yet, so their first window gets the right layout.
local saved = io.open(stateFile, "r")
if saved then
  for line in saved:lines() do
    local workspace, layout = line:match("^([1-9]%d*) (%a+)$")
    if workspace and tonumber(workspace) <= 2147483647 and nextLayout[layout] then
      layouts[workspace] = layout
    end
  end
  saved:close()
  for workspace, layout in pairs(layouts) do apply(workspace, layout) end
end

local function save()
  local pending = stateFile .. ".new"
  local file, err = io.open(pending, "w")
  if not file then return nil, err end

  local rows = {}
  for workspace, layout in pairs(layouts) do
    table.insert(rows, workspace .. " " .. layout)
  end
  table.sort(rows)
  local written, writeError = file:write(table.concat(rows, "\n"), "\n")
  local closed, closeError = file:close()
  if written and closed then
    local renamed, renameError = os.rename(pending, stateFile)
    if renamed then return true end
    err = renameError
  else
    err = writeError or closeError
  end
  os.remove(pending)
  return nil, err
end

local function cycle()
  if hl.get_active_special_workspace() then return end
  local workspace = hl.get_active_workspace()
  if not workspace or not workspace.id or workspace.id <= 0 then return end

  local id = tostring(workspace.id)
  local previous = layouts[id]
  -- Runtime rules may take effect after the callback returns. The saved
  -- choice is already authoritative for a second press in the same frame.
  local layout = nextLayout[previous or workspace.tiled_layout] or "dwindle"
  layouts[id] = layout
  local savedOk, err = save()
  if not savedOk then
    layouts[id] = previous
    print("desktop-shell: could not save workspace layout: " .. tostring(err))
    return
  end
  apply(id, layout)
  hl.dispatch(hl.dsp.event("desktop-shell:workspace-layout"))
end

local function scroll(action)
  local workspace = hl.get_active_special_workspace() or hl.get_active_workspace()
  if workspace and workspace.tiled_layout == "scrolling" then
    hl.dispatch(hl.dsp.layout(action))
  end
end

return { cycle = cycle, scroll = scroll }
