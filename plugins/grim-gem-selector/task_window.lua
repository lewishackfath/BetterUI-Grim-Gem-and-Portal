-- One instance per dialog. The game owns the title bar, X and row actions.
-- active lives for one opening. choice survives close and reload. A
-- temporary compact fallback never changes the user's saved preference.
local View = require("view")
local Model = require("model")
local Frames = require("frames")
local Log = require("diagnostics")
local TaskWindow = {}

local function destroy(node)
    if node then pcall(function() node:Destroy() end) end
end

-- The optional row highlight belongs to the viewport, which can be rebuilt
-- independently of the title bar. Look it up without reading the old marker.
local function clearMarker(state)
    local marker, current = state.marker, state.markerCurrent
    state.marker, state.markerCurrent = nil, nil
    if not marker then return end
    if current then
        local ok, live = pcall(current)
        if not ok or not live then return end
    end
    destroy(marker)
end

-- The marker scrolls with the viewport contents. It never takes input or
-- substitutes a click target. The player can still scroll the entire list.
local function mark(api, state, snapshot, preview, restored, hosts)
    -- Resolve positions again after restoring the frame. The full-width
    -- list has a different scroll range and different row positions.
    if not Model.sameTasks(snapshot, restored) then return end
    local _, _, viewport = hosts(api)
    if not viewport then return end
    local entry
    for _, row in ipairs(restored.entries) do
        if row.key == preview.key and row.name == preview.name then entry = row; break end
    end
    if not entry then return end
    local x, y = entry.x, entry.y
    local limit = math.max(0, viewport.scrollHeight - viewport.height)
    local top = math.max(0, math.min(limit, y - (viewport.height - entry.height) // 2))
    viewport:SetScrollPos(viewport.scrollX, top)
    local marker = api.Canvas.new(viewport)
    state.marker = marker
    local interface, static = viewport.interfaceID, viewport.staticID
    local category, dynamic = marker.categoryID, marker.dynamicID
    local function lookup() return viewport:GetChild(category, dynamic) end
    local ok, child = pcall(lookup)
    local tracked = ok and child == marker
    state.markerCurrent = function()
        return api.Interfaces:GetComponent(interface, static) == viewport
            and (not tracked or lookup() == marker)
    end
    marker.clickthrough = true
    marker.enabled = false
    marker:SetPos(x - 1, y - 1)
    marker:SetSize(entry.width + 2, entry.height + 2)
    marker:MoveToFront()
    marker:AddOutline(1, 1, entry.width, entry.height, 2, 0xFFD47AFF)
    state.markerFingerprint = Model.fingerprint(restored)
end

-- PrettyUI builds tooltip sprites on first hover. A game-owned header can
-- already contain those IDs, so build a reusable, click-through hint using
-- the finder's own allocator. Hover handlers only change text and visibility.
local function hoverHint(api, ids, parent, x, y, width)
    local root, text
    local ok = pcall(function()
        root = api.Layer.new(parent)
        root.hidden, root.clickthrough = true, true
        root:SetPos(x, y)
        root:SetSize(width, 24)
        local frame = api.Canvas.new(root)
        frame.clickthrough = true
        frame:SetSize(width, 24)
        frame:AddRectangle(0, 0, width, 24, 0xA48A56FF)
        frame:AddRectangle(1, 1, width - 2, 22, 0x211F1DFF)
        text = api.Text.new(root)
        text.clickthrough = true
        text:SetSize(width, 24)
        text.font = ids.Font.MUSEO_SANS_13PT_REGULAR or ids.Font.MUSEO_SANS_15PT_REGULAR
        text.rgba = 0xF1E4C9FF
        text:AlignTo(api.AlignMode.CENTRE, api.AlignMode.CENTRE)
    end)
    -- An unavailable hint must never disable the underlying button.
    if not ok then destroy(root); root = nil end
    local hint = {layer = root}
    function hint:place(left, top)
        if root then root:SetPos(left, top) end
    end
    function hint:show(caption)
        if not root then return end
        text.content = caption
        root:MoveToFront()
        root.hidden = false
    end
    function hint:hide()
        if root and not root.hidden then root.hidden = true end
    end
    function hint:raise()
        if root and not root.hidden then root:MoveToFront() end
    end
    function hint:destroy()
        destroy(root)
        root = nil
    end
    return hint
end

-- PrettyUI's named button sets include hover and pressed states. The small
-- canvas keeps the exact same control available on clients without PrettyUI.
local function eyeButton(api, ids, parent, pretty, click, live)
    local layer = api.Layer.new(parent)
    local eye = {layer = layer}
    layer:SetPos(8, 5)
    layer:SetSize(22, 22)
    layer.enabled, layer.clickthrough = true, false
    layer:MoveToFront()
    local hint = hoverHint(api, ids, parent, 8, live and 31 or 40, 132)
    eye.hintLayer = hint.layer
    local function bindHover(target)
        target:Subscribe(api.Hook.ONMOUSEOVER, "grim-gem-eye-hint", function()
            if eye.disposed or (live and not live()) then return end
            hint:show(eye.standard and "Show boss grid" or "Show standard list")
            return true
        end)
        target:Subscribe(api.Hook.ONMOUSELEAVE, "grim-gem-eye-hint", function()
            if eye.disposed or (live and not live()) then return end
            hint:hide()
            return true
        end)
    end
    local widget, mount, canvas
    local function fallback()
        destroy(widget)
        destroy(mount)
        widget, mount = nil, nil
        canvas = api.Canvas.new(layer)
        canvas:SetSize(22, 22)
        canvas.clickthrough = true
        layer:Subscribe(api.Hook.ONCLICK, "grim-gem-switch", click)
        bindHover(layer)
    end
    if pretty then
        local ok = pcall(function()
            mount = api.Layer.new(layer)
            mount:SetSize(22, 22)
            widget = pretty.SpriteButton.new(mount, "EYE", click, {
                categoryID = "auto", width = 22, height = 22,
            })
            bindHover(widget.root)
        end)
        if not ok then fallback() end
    else
        fallback()
    end

    function eye:place(left, top)
        layer:SetPos(left, top)
        hint:place(left, top + 28)
    end
    function eye:hideHint() hint:hide() end
    function eye:raise()
        layer:MoveToFront()
        hint:raise()
    end
    function eye:setStandard(standard)
        if self.standard == standard then return end
        self.standard = standard
        hint:hide()
        if widget then
            if pcall(function() widget:SetSprite(standard and "HIDE" or "EYE") end) then return end
            fallback()
        end
        local gold = 0xECC76DFF
        canvas:Clear()
        for _, sign in ipairs({-1, 1}) do
            local y = 11 + sign * 5
            canvas:AddLine(2, 11, 7, y, 2, gold)
            canvas:AddLine(7, y, 15, y, 2, gold)
            canvas:AddLine(15, y, 20, 11, 2, gold)
        end
        canvas:AddRectangle(9, 9, 4, 4, gold)
        if standard then canvas:AddLine(3, 19, 19, 3, 2, gold) end
    end
    function eye:destroy(detached, hintDetached)
        self.disposed = true
        if not hintDetached then hint:destroy() end
        if detached then return end
        destroy(widget)
        destroy(layer)
    end
    eye:setStandard(false)
    return eye
end

-- Two opposing gold arrows indicate the action. Keep the hit area off
-- the title text so the rest of the native title bar stays draggable.
local function sizeButton(api, ids, header, click, live)
    local layer = api.Layer.new(header)
    local button = {layer = layer}
    layer:SetPos(36, 5)
    layer:SetSize(22, 22)
    layer.enabled, layer.clickthrough = true, false
    layer:MoveToFront()
    local canvas = api.Canvas.new(layer)
    canvas:SetSize(22, 22)
    canvas.clickthrough = true
    local hint = hoverHint(api, ids, header, 36, 31, 112)
    button.hintLayer = hint.layer
    local function draw()
        if button.disposed then return end
        if button.hovered then
            hint:show(button.large and "Make smaller" or "Make larger")
        else
            hint:hide()
        end
        canvas:Clear()
        local colour = button.hovered and 0xFFF1B9FF or 0xEAC16AFF
        if button.hovered then canvas:AddRectangle(0, 0, 22, 22, 0x6D552EDD) end
        for _, sign in ipairs({-1, 1}) do
            local tip = sign * (button.large and 2 or 8)
            local arm = sign * (button.large and 5 or -5)
            local x, y = 11 + tip, 11 - tip
            canvas:AddLine(x, y, x + arm, y, 2, colour)
            canvas:AddLine(x, y, x, y - arm, 2, colour)
            canvas:AddLine(x, y, x + arm, y - arm, 2, colour)
        end
    end
    function button:update(large, standard)
        layer.hidden = standard
        if self.large == large and not (standard and self.hovered) then return end
        if standard then self.hovered = false end
        self.large = large
        draw()
    end
    function button:destroy(detached, hintDetached)
        self.disposed = true
        if not hintDetached then hint:destroy() end
        if detached then return end
        destroy(layer)
    end
    function button:raise()
        layer:MoveToFront()
        hint:raise()
    end
    local function hover(over)
        if button.disposed or not live() then return end
        button.hovered = over
        draw()
    end
    layer:Subscribe(api.Hook.ONMOUSEOVER, "grim-gem-size", function() hover(true) end)
    layer:Subscribe(api.Hook.ONMOUSELEAVE, "grim-gem-size", function() hover(false) end)
    layer:Subscribe(api.Hook.ONCLICK, "grim-gem-size", click)
    return button
end

-- The eye and the arrows are independent. Remember the last grid size even
-- while the standard list is preferred. Never store searches or boss names.
local function loadView(db, key)
    local ok, value = pcall(function() return db:GetStructuredData(key) end)
    if not ok then Log.warn(key .. ".load", "Could not read the saved view. Using the default.") end
    if ok and type(value) == "table" and type(value.standard) == "boolean"
        and type(value.compact) == "boolean" then
        return {standard = value.standard, compact = value.compact}
    end
    return {standard = false, compact = false}
end

function TaskWindow.new(api, ids, source, icons, pretty, db, assignment)
    local self = {}
    -- A failure suspends mounting until close. A repeated mismatch produces
    -- a warning. Compact mode can also be forced for just this opening.
    local active, failed, pendingIssue, compact
    local choice = loadView(db, source.viewKey)
    local hosts = source.hosts
    local function readSource() return source.read(api) end

    -- Native scripts can rebuild the same interface in place. Old handles
    -- can still report visibleGlobal, and even the IDs may have been reused.
    -- Only trust a lookup if it round-trips the exact component on this client.
    local function track(state, outer, header)
        local checks = {}
        local function watch(name, node, lookup)
            local ok, current = pcall(lookup)
            if not ok or not current or current ~= node then return false end
            checks[#checks + 1] = {name = name, node = node, lookup = lookup}
            return true
        end
        local function child(name, node)
            if not node then return end
            local category, dynamic = node.categoryID, node.dynamicID
            if not watch(name, node, function() return header:GetChild(category, dynamic) end) then
                watch(name, node, function() return api.Interfaces:GetComponent(source.interfaceID, source.borderID, category, dynamic) end)
            end
        end
        watch("border", header, function() return api.Interfaces:GetComponent(source.interfaceID, source.borderID) end)
        watch("content", outer, function() return api.Interfaces:GetComponent(source.interfaceID, source.outerID) end)
        local function title() return api.Interfaces:GetComponent(table.unpack(source.title)) end
        watch("title", title(), title)
        child("eye", state.eye.layer)
        child("eyeHint", state.eye.hintLayer)
        if state.sizeButton then
            child("size", state.sizeButton.layer)
            child("sizeHint", state.sizeButton.hintLayer)
        end
        if state.view then child("grid", state.view.panel) end
        state.checks = checks
    end

    local function missing(check)
        local ok, current = pcall(check.lookup)
        return not ok or current ~= check.node
    end

    local function replaced(state)
        for _, check in ipairs(state.checks) do
            if missing(check) then return check.name end
        end
    end

    -- The client can redraw its rows above surviving controls without
    -- changing any IDs or text. Only raise our own layers, with hints last.
    local function present(state)
        if not state.standard then
            state.view.panel:MoveToFront()
            if state.sizeButton then state.sizeButton:raise() end
        end
        state.eye:raise()
    end

    local function remember(standard, small)
        if choice.standard == standard and choice.compact == small then return end
        choice = {standard = standard, compact = small}
        local ok, saved = pcall(function() return db:SetStructuredData(source.viewKey, choice) end)
        if not ok or not saved then
            Log.warn(source.viewKey .. ".save", "Could not save the view. Change applies this session.")
        end
    end

    -- An unloaded interface has already lost its children. Even calling
    -- Destroy on them can enter the native client with an expired handle.
    -- Check static ownership before inspecting any of the dynamic controls.
    local function stillMounted(state)
        if source.windowState then
            local status, _, header = source.windowState(api)
            return status == "open" and header == state.header
        end
        return api.Interfaces:GetInterface(source.interfaceID) ~= nil
            and api.Interfaces:GetComponent(source.interfaceID, source.borderID) == state.header
    end

    -- Native input can arrive after an X click but before the next Draw.
    -- Check the owning window first, then its tracked children.
    local function currentControls(state)
        return stillMounted(state) and not replaced(state)
    end

    local function canUse(state)
        if active ~= state or state.suspended or not state.checks then return false end
        local ok, current = pcall(currentControls, state)
        return ok and current
    end

    local function remove()
        local state = active
        active = nil
        if not state then return end
        local ok, mounted = pcall(stillMounted, state)
        local detached = not ok or not mounted
        -- Reopening can keep the static header and replace any subset of
        -- its children. Check all tracked handles before destroying any.
        -- A recycled ID does not give us ownership of its new occupant.
        local retired = {}
        if not detached then
            for _, check in ipairs(state.checks or {}) do
                if missing(check) then retired[check.node] = true end
            end
            clearMarker(state)
        end
        local function dispose(button)
            if button then
                button:destroy(detached or retired[button.layer], detached or retired[button.hintLayer])
            end
        end
        dispose(state.eye)
        dispose(state.sizeButton)
        if state.view then state.view:destroy(detached, retired[state.view.panel]) end
        -- The outer modal is owned by the shared HUD, not the retiring dialog.
        Frames.restore(state.changes, detached)
    end

    -- The client can hide 1761 before it unloads, or briefly hide it to
    -- rebuild the list. Leave its children alone until it is visible again.
    -- Release the shared HUD so a different dialog can claim it meanwhile.
    local function closing()
        if not active or not source.windowState then return false end
        local status = source.windowState(api)
        if status == "hidden" then
            if not active.suspended then
                active.suspended = true
                Frames.restore(active.changes, true)
                active.changes = nil
                pendingIssue, compact = nil, false
            end
            return true
        end
        if status == "closed" then
            remove()
            failed, pendingIssue, compact = false, nil, false
            return true
        end
        if active.suspended then remove() end
        return false
    end

    local function fail(err)
        remove()
        failed = true
        Log.error(source.viewKey .. ".window", "Picker failed. Using the original list.", err)
    end

    local function grow(state, outer, root, snapshot)
        if state.changes or state.compact or compact then return snapshot end
        state.changes = Frames.fit(api, outer, root, source.borderID, source.windowState)
        if not state.changes then state.compact = true; return snapshot end
        local resized = readSource()
        if hosts(api) and Model.sameTasks(snapshot, resized) then return resized end
        Frames.restore(state.changes)
        state.changes, state.compact = nil, true
        -- A partial native rebuild is temporary. Retry on a later draw.
        local restored = readSource()
        if hosts(api) and restored.status == "ready" then return restored end
    end

    -- Keep the cheap dimension check independent of the boss label scan.
    function self:step()
        local changes = active and active.changes
        if not changes then return end
        local ok, stop = pcall(closing)
        if not ok then fail(stop); return end
        if stop then return end
        changes.repairs = 0
        Frames.sync(api, changes)
    end

    local function resizeGrid(state)
        if not canUse(state) or state.standard then return end
        local snapshot = readSource()
        local outer, header, _, root = hosts(api)
        if snapshot.status ~= "ready" or not outer then remove(); return end
        local shrinking = state.changes ~= nil
        state.view:release()
        if shrinking then
            Frames.restore(state.changes)
            state.changes, state.compact = nil, true
            snapshot = readSource()
        else
            state.compact = false
            snapshot = grow(state, outer, root, snapshot)
        end
        if not snapshot or snapshot.status ~= "ready" then remove(); return end
        state.view:update(snapshot)
        state.view.panel:MoveToFront()
        state.sizeButton:update(state.changes ~= nil, false)
        if shrinking or state.changes then remember(false, shrinking) end
    end

    local function mountSize(state, header)
        if state.sizeButton then state.sizeButton:destroy() end
        state.sizeButton = sizeButton(api, ids, header, function()
            local ok, err = pcall(resizeGrid, state)
            if not ok then fail(err) end
        end, state.live)
        state.sizeButton:update(state.changes ~= nil, state.standard)
    end

    local mountGrid
    local function showGrid(state, outer, header, root, snapshot)
        state.standard = false
        snapshot = grow(state, outer, root, snapshot)
        if not snapshot then remove(); return end
        if not state.sizeButton and (state.changes or (choice.compact and Frames.canGrow(api, root))) then
            mountSize(state, header)
        end
        if state.view then
            state.view:update(snapshot)
            state.view.panel.hidden = false
            if not state.view.direct and not state.view.preview then state.view:render(false) end
            state.view.panel:MoveToFront()
        else
            mountGrid(state, outer, header, snapshot)
        end
        return true
    end

    -- The eye changes the saved view. A preview's "Show in list" temporarily
    -- returns to the native list and marks the revalidated row. Direct
    -- selection goes through native_rows.lua and never calls this path.
    local function toggle(state, locate, previous)
        if not state or not canUse(state) then return end
        local snapshot = readSource()
        local outer, header, _, root = hosts(api)
        if snapshot.status ~= "ready" or not outer then remove(); return end
        local view = state.view
        clearMarker(state)
        if state.standard then
            if not showGrid(state, outer, header, root, snapshot) then return end
        else
            if Model.fingerprint(snapshot) ~= view.fingerprint then
                view:update(snapshot)
                if locate then return end
            end
            local preview = locate and view.preview
            if previous then
                preview = assignment:find(snapshot)
                if not preview or preview.key ~= previous.key or preview.name ~= previous.name then
                    view:update(snapshot)
                    return
                end
            end
            view:release()
            view.panel.hidden = true
            Frames.restore(state.changes)
            state.changes, state.standard = nil, true
            if preview then
                local ok, err = pcall(mark, api, state, snapshot, preview, readSource(), hosts)
                if not ok then
                    clearMarker(state)
                    Log.warn(source.viewKey .. ".marker", "Could not highlight the original row.", err)
                end
            end
        end
        state.eye:setStandard(state.standard)
        if state.sizeButton then state.sizeButton:update(state.changes ~= nil, state.standard) end
        track(state, outer, header)
        -- Locating a row is a one-off action, not a change of preference.
        if not locate then remember(state.standard, choice.compact) end
    end

    function self:toggle(owner)
        local ok, err = pcall(toggle, owner or active, false)
        if not ok then fail(err) end
    end

    function self:eye(parent, owner, onClick)
        return eyeButton(api, ids, parent, pretty, onClick or function() self:toggle(owner) end, owner and owner.live)
    end

    function self:mode()
        local shown = active ~= nil and not active.suspended
        return shown, shown and active.standard
    end

    -- Reuse a search after replacing the grid, but only carry the selected
    -- index forward if the same snapshot still describes the native rows.
    mountGrid = function(state, outer, header, snapshot)
        local old = state.view
        if old then old:destroy() end
        local view = View.new(api, ids, outer, readSource, icons, {
            overlay = header, source = source, locate = function() toggle(state, true) end,
            assignment = assignment, live = state.live,
            recall = function(entry) toggle(state, true, entry) end,
        })
        state.view = view
        if old then
            view.query = old.query
            view.search.content = old.query
        end
        view:update(snapshot)
        if old and view.fingerprint == old.fingerprint and view.shown[old.index] then
            view.index = old.index
            view:render(old.preview ~= nil)
        end
        view.panel:MoveToFront()
    end

    local function isShown(layer) return layer.visibleGlobal end
    local function visible(layer)
        local ok, shown = pcall(isShown, layer)
        return ok and shown == true
    end

    local function mount(outer, header, root, snapshot, changes)
        local state = {header = header, standard = choice.standard, compact = choice.compact, changes = changes}
        active = state
        state.live = function() return canUse(state) end
        state.eye = self:eye(header, state)
        state.eye:setStandard(state.standard)
        if not state.standard and not showGrid(state, outer, header, root, snapshot) then return end
        track(state, outer, header)
    end

    local function refresh(snapshot, replacement)
        if closing() then return end
        -- Reopening can discard all dynamic children without unloading the interface.
        -- If the expanded frame itself survived, keep its original size
        -- record and listeners instead of shrinking and growing it again.
        if active and snapshot.status ~= "closed" then
            replacement = replacement or replaced(active)
            if replacement or (not visible(active.eye.layer)
                and (active.standard or not visible(active.view.panel))) then
                compact, pendingIssue = false, nil
                local changes = active.changes
                if snapshot.status == "ready" and changes and not changes.rejected
                    and not choice.standard and not choice.compact then
                    local outer, header, _, root = hosts(api)
                    if outer and outer == active.view.parent and root == changes.root
                        and root.parent == changes.content and header == changes.clips[2].node then
                        active.changes = nil
                        remove()
                        mount(outer, header, root, snapshot, changes)
                        return
                    end
                end
                remove()
                snapshot = readSource()
            end
        end
        if snapshot.status ~= "ready" then
            if active and active.changes and not active.changes.confirmed
                and snapshot.status == "changed" then compact = true end
            remove()
            if snapshot.status == "unreadable" then
                Log.error(source.viewKey .. ".read", "Cannot read the list. Using the original interface.", snapshot.mismatch)
            elseif snapshot.status == "changed" then
                return "layout", snapshot.reason, snapshot.mismatch
            end
            if snapshot.status == "closed" then failed, pendingIssue, compact = false, nil, false end
            return
        end
        if failed then return end
        local outer, header, _, root = hosts(api)
        if not outer then
            remove()
            return "frame"
        end
        pendingIssue = nil
        if not active then
            mount(outer, header, root, snapshot)
            return
        end
        local view = active.view
        local previousEye, previousSize = active.eye, active.sizeButton
        if view and view.failed then
            -- The input handler already logged the underlying error.
            remove()
            failed = true
            return
        end
        if not visible(active.eye.layer) then
            if active.replacedEye then fail("Title switch did not remain visible."); return end
            active.replacedEye = true
            active.eye:destroy()
            active.eye = self:eye(header, active)
            active.eye:setStandard(active.standard)
        else
            active.replacedEye = false
        end
        if active.standard then
            if active.marker and Model.fingerprint(snapshot) ~= active.markerFingerprint then
                clearMarker(active)
            end
        else
            if active.changes and active.changes.rejected then
                Frames.restore(active.changes)
                active.changes, active.compact = nil, true
                if active.sizeButton then active.sizeButton:update(false, false) end
                Log.warn(source.viewKey .. ".size", "Client limited the frame. Keeping compact size.")
            elseif active.changes and not active.changes.dragging then
                Frames.settle(active.changes)
            end
            if active.sizeButton and not visible(active.sizeButton.layer) then
                mountSize(active, header)
            end
            if not visible(view.panel) or not visible(view.parent) then
                -- A native rebuild can discard the previous dynamic children.
                if active.remounted then fail("Task grid did not remain visible."); return end
                active.remounted = true
                mountGrid(active, outer, header, snapshot)
            else
                active.remounted = false
                view:update(snapshot)
            end
        end
        if previousEye ~= active.eye or previousSize ~= active.sizeButton or view ~= active.view then
            track(active, outer, header)
        end
        present(active)
    end

    function self:update(snapshot)
        local ok, issue, reason, detail = pcall(refresh, snapshot)
        if not ok then fail(issue); return end
        -- Native rows and frames can load on different draws. Only warn
        -- if the same mismatch survives two periodic checks.
        local signature = reason or issue
        if issue and signature == pendingIssue then
            if issue == "layout" then
                Log.warn(source.viewKey .. ".layout",
                    reason or "Unrecognised list layout. Waiting for the original rows.", detail)
            elseif issue == "frame" then
                Log.warn(source.viewKey .. ".frame", "Frame did not match. Keeping the standard list.")
            end
        end
        pendingIssue = signature
    end

    -- Check a fixed number of handles to detect a new opening or rebuild.
    -- A live click map additionally verifies every target in checkRows.
    local function checkOpening()
        if closing() then return end
        if not api.Interfaces:GetInterface(source.interfaceID) then
            if active or failed or compact or pendingIssue then refresh({status="closed"}) end
            return
        end
        if failed then return end
        local replacement = active and replaced(active)
        if active and not replacement and visible(active.eye.layer) and (active.standard or
            (visible(active.view.panel) and visible(active.view.parent)
            and (not active.sizeButton or visible(active.sizeButton.layer)))) then
            active.replacedEye, active.remounted = false, false
            return
        end
        refresh(readSource(), replacement)
    end

    function self:draw()
        local ok, err = pcall(checkOpening)
        if not ok then fail(err); return end
        if active and active.suspended then return end
        if active and active.changes then Frames.draw(api, ids, active.changes) end
        if active and active.view and active.view.direct then
            local checked, problem = pcall(active.view.checkRows, active.view)
            if not checked then fail(problem) end
        end
    end

    function self:shutdown()
        remove()
        failed, pendingIssue, compact = false, nil, false
    end
    return self
end

return TaskWindow
