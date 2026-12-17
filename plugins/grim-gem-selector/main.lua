-- BetterUI - Grim Gem and Portal. This module owns the two live pickers,
-- the sidebar and the settings cog. Both panels share preference state.
-- Only RuneScape's own 2D controls handle a choice.
-- No game actions, input emulation, HTTP, or chat access.
local Reader = require("reader")
local Portal = require("portal")
local View = require("view")
local Icons = require("icons")
local Assignment = require("assignment")
local TaskOptions = require("task_options")
local PortalOptions = require("portal_options")
local Log = require("diagnostics")
Log.configure(PersistentDB)

-- The eye can outlive a lookup of the header that owns it. Keep finder
-- descendants in a different range from PrettyUI's low-numbered widget IDs.
-- The client owns the namespace, so check it and tolerate a stale nil lookup.
local nextID = 0
local function pickerChild(api, native, parent, host)
    -- Leave room at the end of each category for input-field internals.
    local capacity = 35 * 220
    local conflicts = 0
    for _ = 1, capacity do
        local category, dynamic = 200 + nextID // 220, nextID % 220
        nextID = (nextID + 1) % capacity
        if not host or not api.Interfaces:GetComponent(host.interfaceID, host.borderID, category, dynamic) then
            local ok, result = pcall(function() return native.new(parent, category, dynamic) end)
            if ok then return result end
            if not tostring(result):find("already exists", 1, true) then error(result, 0) end
            conflicts = conflicts + 1
            if conflicts >= 32 then error(result, 0) end
        end
    end
    error("No free picker component IDs", 0)
end

-- Wrap widget creation only. All component lookups and event handling
-- continue to use the client API.
local function drawingAPI(api)
    if not api then return end
    local drawing = {}
    -- Track the exact objects returned by our constructors. A nested client
    -- handle is not guaranteed to repeat the static header's ID fields.
    -- A source table identifies a picker header. False marks another
    -- plugin-owned parent. Nil means the client must allocate a root.
    local owners = setmetatable({}, {__mode = "k"})
    for _, name in ipairs({"Layer", "Canvas", "Text", "Check", "Button", "InputField", "Rectangle", "Sprite", "Model", "List"}) do
        local native = api[name]
        drawing[name] = {new = function(parent)
            local host, node = owners[parent]
            if host ~= nil then
                node = pickerChild(api, native, parent, host)
            else
                -- Only the client assigns roots on a native static component.
                node = native.new(parent)
                host = false
                for _, source in ipairs({Reader, Portal}) do
                    if parent.interfaceID == source.interfaceID and parent.staticID == source.borderID then
                        host = source
                        break
                    end
                end
            end
            owners[node] = host
            return node
        end}
    end
    return setmetatable(drawing, {__index = api})
end
local drawing = drawingAPI(ui)
local icons = Icons.new(rsprite, id)
local assignment = Assignment and Assignment.new(PersistentDB)
local taskOptions = TaskOptions.new(PersistentDB)
local portalOptions = PortalOptions.new(PersistentDB)
local views = {}
local elapsed = 0

-- A picker owns one game interface. The view and enable keys intentionally
-- stay stable when the public plugin name changes.
local TaskWindow = require("task_window")
local Frames = require("frames")

local function picker(source, key, label, history)
    local ok, saved = pcall(function() return PersistentDB:GetBool(key) end)
    if not ok then Log.warn(key .. ".read", "Could not read " .. label .. " preference. Using the default.") end
    return {
        key = key, label = label, enabled = not ok or saved ~= false,
        window = TaskWindow.new(drawing, id, source, icons, prettyui, PersistentDB, history,
            source == Reader and taskOptions or nil, source == Portal and portalOptions or nil),
    }
end
local gem = picker(Reader, "gemEnabled", "Grim Gem", assignment)
local portal = picker(Portal, "portalEnabled", "War's Portal Attunement")
portal.shortLabel = "War's Portal"
local pickers = {gem, portal}

-- Refresh the shared modal once. Only periodic samples can confirm a
-- previous assignment. The two settings panels only need task names.
local function refreshPickers(observe)
    local current, snapshot
    for _, item in ipairs(pickers) do
        if item.enabled then
            local data = item.window.read()
            if observe and item == gem and assignment then
                assignment:observe(data.status == "closed" and not data.hidden)
            end
            if data.status == "closed" then
                item.window:update(data)
            elseif not current or (snapshot.status ~= "ready" and data.status == "ready") then
                current, snapshot = item, data
            end
        end
    end
    if current then current.window:update(snapshot) end
    if current == gem and snapshot.status == "ready" then return snapshot end
    return {status="closed", entries={}}
end

local function closePanel(name)
    local view = views[name]
    views[name] = nil
    if not view then return end
    view:closeManager()
    view:destroy()
    if view.changes then Frames.restore(view.changes) end
end

-- A hidden Hub panel can be shown again without a new ready event.
-- Release its popup and frame adjustments while keeping the panel reusable.
local function refreshPanel(name, view, snapshot)
    if view.failed then closePanel(name); return end
    if view.parent.visibleGlobal ~= true then
        view:closeManager()
        if view.changes then Frames.restore(view.changes) end
        view.changes, view.measured = nil, false
        return
    end
    view:syncSettings()
    if name == "settings" and Frames and not view.measured and view.parent.width > 0 and view.parent.height > 0 then
        view.measured = true
        view.changes = Frames.fit(ui, view.parent)
    end
    view:update(snapshot)
end

local function panelError(name, err)
    Log.error(name .. ".panel", "Panel closed. Reopen it to retry.", err)
    closePanel(name)
end

local function refreshPanels(observe)
    local snapshot = refreshPickers(observe)
    for name, view in pairs(views) do
        local ok, err = pcall(refreshPanel, name, view, snapshot)
        if not ok then panelError(name, err) end
    end
end

-- Never save, scan, resize or destroy controls while the client is
-- dispatching a checkbox press. Only retain the final requested value.
local function requestEnabled(item, enabled)
    -- ONBUTTONPRESSED supplies integer current/previous values. Lua treats
    -- zero as truthy, so convert explicitly. Also accept boolean clients.
    if enabled == 0 or enabled == 1 then
        enabled = enabled == 1
    elseif enabled == nil then
        -- A sender-only press toggles the last request, so two fast
        -- presses cancel without reading a native handle inside the hook.
        local previous = item.pending
        if previous == nil then previous = item.enabled end
        enabled = not previous
    elseif type(enabled) ~= "boolean" then
        return
    end
    item.pending = enabled
end

local function applyEnabled(item, enabled)
    item.enabled = enabled
    if not enabled then
        item.window:shutdown()
        if item == gem and assignment then assignment:observe(false) end
    end
    local ok, saved = pcall(function() return PersistentDB:SetBool(item.key, enabled) end)
    if not ok or not saved then
        Log.warn(item.key .. ".save", "Could not save " .. item.label .. " preference. Change applies this session.")
    end
end

local function openPanel(name, event)
    closePanel(name)
    local ok, err = pcall(function()
        local controls = {
            name = name, sidebar = name == "content",
            portalOptions = portalOptions,
            settings = pickers,
            managerOptions = taskOptions,
            setEnabled = requestEnabled,
            closeManagers = function()
                for _, other in pairs(views) do other:closeManager() end
            end,
        }
        local view = View.new(drawing, id, event.component, nil, nil, controls)
        views[name] = view
        if name == "settings" then
            refreshPanel(name, view, refreshPickers(false))
        else
            refreshPanel(name, view, {status="closed", entries={}})
        end
    end)
    if not ok then panelError(name, err) end
end

-- When the game swaps modal owners on the same draw, detach the old
-- overlay first so it cannot restore the new owner's expanded frame.
local function draw()
    local first, second = gem, portal
    if portal.window:isActive() then first, second = portal, gem end
    if first.enabled then first.window:draw() end
    if second.enabled and not first.window:isActive() then second.window:draw() end
end

Event.ContentLayerReady.Subscribe("grim-gem-content", function(event) openPanel("content", event) end)
Event.SettingsLayerReady.Subscribe("grim-gem-settings", function(event) openPanel("settings", event) end)

-- Draw checks live controls every frame. Logic handles pending preferences,
-- refreshes both panels every ten ticks or after a change, then saves logs.
Event.Logic.Subscribe("grim-gem-refresh", function(event)
    if event then Log.setTick(event.logicTick) end
    -- Consume each request once before inspecting open windows. False is a
    -- real value here. Only nil means that the picker has no pending change.
    local changed = false
    for _, item in ipairs(pickers) do
        local pending = item.pending
        item.pending = nil
        if pending ~= nil and pending ~= item.enabled then
            local ok, err = pcall(applyEnabled, item, pending)
            if not ok then
                Log.error(item.key .. ".apply", "Could not apply the grid preference. Reload the plugin.", err)
            end
            changed = true
        end
    end
    if Event.Draw then
        for _, item in ipairs(pickers) do
            if item.enabled then item.window:step() end
        end
    else
        draw()
    end
    elapsed = elapsed + 1
    if elapsed >= 10 then
        elapsed = 0
        refreshPanels(true)
    elseif changed or portalOptions.dirty or taskOptions.dirty or (views.settings and views.settings.pendingTask)
        or (views.content and views.content.pendingTask) then
        refreshPanels()
    end
    taskOptions:flush()
    portalOptions:flush()
    Log.flush(PersistentDB)
end)

if Event.Draw then
    Event.Draw.Subscribe("grim-gem-layout", draw)
end

-- Restore live controls before the final writes so a failed save cannot
-- leave a picker or the shared modal in its expanded layout.
function PluginShutdown()
    closePanel("content")
    closePanel("settings")
    for _, item in ipairs(pickers) do item.window:shutdown() end
    taskOptions:flush()
    portalOptions:flush()
    Log.flush(PersistentDB)
end

