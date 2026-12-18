-- One instance per dialog. The game owns the title bar, X and row actions.
-- active lives for one opening. choice survives close and reload. A
-- temporary list fallback never changes the user's saved preference.
local View = require("view")
local Model = require("model")
local List = require("task_list")
local Sort = require("sort_order")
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
    local _, _, viewport = hosts()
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
    local hint = hoverHint(api, ids, parent, 8, 31, 132)
    eye.hintLayer = hint.layer
    local function bindHover(target)
        target:Subscribe(api.Hook.ONMOUSEOVER, "grim-gem-eye-hint", function()
            if eye.disposed or not live() then return end
            hint:show(eye.standard and "Gallery view" or "List view")
            return true
        end)
        target:Subscribe(api.Hook.ONMOUSELEAVE, "grim-gem-eye-hint", function()
            if eye.disposed or not live() then return end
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

-- Read the view flag alone. Older saves may have a retired size flag.
local function loadView(db, key)
    local ok, value = pcall(function() return db:GetStructuredData(key) end)
    if not ok then Log.warn(key .. ".load", "Could not read the saved view. Using the default.") end
    return {standard = ok and type(value) == "table" and value.standard == true}
end

-- The source supplies dialog-specific IDs, host checks and a snapshot
-- reader. Exactly one option set belongs to each window. Only the Grim
-- Gem receives assignment history and offers the previous-task shortcut.
function TaskWindow.new(api, ids, source, icons, pretty, db, assignment, taskOptions, portalOptions)
    local self = {}
    -- A failure suspends mounting until close. A repeated mismatch produces
    -- a warning. A failed expansion only affects this opening.
    local active, failed, pendingIssue
    local listOnly = false
    local choice = loadView(db, source.viewKey)
    local preferences = taskOptions or portalOptions
    local function hosts() return source.hosts(api,active and active.inset) end
    local function readSource() return source.read(api, active and active.list) end
    self.read = readSource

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
        child("sort", state.sortButton)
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
        elseif state.sortButton then
            state.sortButton:MoveToFront()
        end
        state.eye:raise()
    end

    local function remember(standard)
        if choice.standard == standard then return end
        choice = {standard = standard}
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

    -- Invalidate callbacks first. The native window may already be gone by
    -- the time the next Logic or Draw event observes a close.
    local function remove()
        local state = active
        active = nil
        if not state then return end
        Log.support(source.viewKey .. ".closed", "Picker detached.")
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
            List.restore(state.list)
            List.releaseInset(state.inset)
            if state.sortButton and not retired[state.sortButton] then destroy(state.sortButton) end
        end
        local function dispose(button)
            if button then
                button:destroy(detached or retired[button.layer], detached or retired[button.hintLayer])
            end
        end
        dispose(state.eye)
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
                if active.view then active.view:closeManager(true) end
                Frames.restore(active.changes, true)
                active.changes = nil
                pendingIssue, listOnly = nil, false
            end
            return true
        end
        if status == "closed" then
            remove()
            failed, pendingIssue, listOnly = false, nil, false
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

    -- A larger frame can trigger a new native layout. Use its fresh snapshot
    -- only when the same tasks survived the resize.
    local function grow(state, outer, root, snapshot)
        if state.changes or listOnly then return snapshot end
        state.changes = Frames.fit(api, outer, root, source.borderID, source.windowState)
        if not state.changes then return snapshot end
        local resized = readSource()
        if hosts() and Model.sameTasks(snapshot, resized) then return resized end
        Frames.restore(state.changes)
        state.changes = nil
        -- A partial native rebuild is temporary. Retry on a later draw.
        local restored = readSource()
        if hosts() and restored.status == "ready" then return restored end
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

    -- The stock portal already has a prompt and a sort control. Cover
    -- those strips only. The middle remains the native scrolling list.
    local function buildTools(state, outer)
        local host = api.Layer.new(state.header)
        state.sortButton = host
        host.enabled, host.clickthrough = true, true
        host:SetSize(0,0,1,1)
        local function strip()
            local bar = api.Canvas.new(host)
            bar.enabled,bar.clickthrough = true,false
            return bar
        end
        state.top, state.bottom = strip(),strip()
        local search = api.InputField.new(host)
        state.listSearch = search
        search.stylesheetID = ids.StyleSheet.INPUT_DEFAULT
        search:Setup(api.TextContentVisibilityMode.VISIBLE,api.InputFieldFilterMode.NONE,80)
        search.emptyText = portalOptions and "Search for a Boss or Destination" or "Search for a Boss"
        search.text.font = ids.Font.MUSEO_SANS_15PT_REGULAR
        search.content = state.query or ""
        search:Subscribe(api.Hook.ONCONTENTCHANGED,"grim-gem-list-search",function(_,_,content)
            if active == state and state.standard and state.list and type(content) == "string" then
                state.pendingQuery = content
            end
        end)
        local function label(text)
            local item = api.Text.new(host)
            item.clickthrough, item.font = true, ids.Font.MUSEO_SANS_15PT_REGULAR
            item.content, item.rgba = text, 0xECC76DFF
            item:AlignTo(api.AlignMode.CENTRE,api.AlignMode.CENTRE)
            return item
        end
        state.empty, state.sortLabel = label("No bosses match your filters."),label("Sort by")
        state.order, state.syncOrder, state.pollOrder = Sort.dropdown(api,ids,host,preferences,function(choice)
            if active == state and state.standard and state.list then state.pendingOrder = choice end
        end)
        track(state,outer,state.header)
    end

    local function positionTools(state, outer)
        local x,y,width,height = outer.x,outer.y,outer.width,outer.height
        local function bar(node,top,h)
            node:SetPos(x,top)
            node:SetSize(width,h)
            node:Clear()
            node:AddRectangle(0,0,width,h,0x211C1CFF)
        end
        local area = state.list.area
        local top = portalOptions and area.y or 32
        local bottom = portalOptions and height-area.y-area.height or 32
        local footer = y+height-bottom
        bar(state.top,y,top)
        bar(state.bottom,footer,bottom)
        state.listSearch:SetPos(x+5,y+(top-25)//2)
        state.listSearch:SetSize(width-10,25)
        local w = math.min(280,width-92)
        state.order:SetPos(x+width-w-5,footer+(bottom-24)//2)
        state.order:SetSize(w,24)
        state.sortLabel:SetPos(x+width-w-80,footer)
        state.sortLabel:SetSize(74,bottom)
        state.empty:SetPos(x,y+top)
        state.empty:SetSize(width,height-top-bottom)
        state.empty.hidden = state.list.visible ~= 0
        state.syncOrder()
        state.sortButton.hidden = false
    end

    local function releaseList(state)
        List.restore(state.list)
        List.releaseInset(state.inset)
        state.list,state.inset,state.pendingQuery,state.pendingOrder = nil,nil,nil,nil
        if state.sortButton then state.sortButton.hidden = true end
    end

    -- Apply text and order together on Draw. A viewport refresh can reset
    -- the old layout just as the dropdown fires. Retain the requested order
    -- across that refresh but never reuse the previous native handles.
    local function sortList(state,outer,snapshot)
        if state.marker or state.sortRejected then return end
        if state.list and state.pollOrder and not state.pendingOrder then state.pollOrder() end
        if state.pendingOrder then
            Sort.change(preferences,state.pendingOrder)
            state.pendingOrder = nil
        end
        if state.pendingQuery then state.query,state.pendingQuery = state.pendingQuery,nil end
        if state.list then
            if state.list.revision == preferences.revision and state.query == state.list.query
                and Model.sameTasks(state.list.snapshot,snapshot)
                and List.sameAvailability(state.list.snapshot,snapshot)
                and List.valid(state.list) then return end
            List.restore(state.list)
            state.list = nil
            snapshot = readSource()
        end
        if snapshot.status ~= "ready" then releaseList(state); return end
        state.list,state.sortRejected = List.sort(api,outer,snapshot,preferences,source,state.query)
        if not state.list then
            releaseList(state)
            if state.sortRejected then
                Log.warn(source.viewKey .. ".sort","The client rejected a row position. Keeping the original order.")
            end
            return
        end
        local area = state.list.area
        if taskOptions and not state.inset then state.inset = List.inset(api,source,area.viewport) end
        if (taskOptions and not state.inset) or (portalOptions and
            (area.y < 25 or outer.height-area.y-area.height < 24)) then
            releaseList(state)
            state.sortRejected = true
            Log.warn(source.viewKey .. ".tools","No space for list controls. Keeping the original layout.")
            return
        end
        if Log.enabled then
            local detail = string.format("Standard order %d, showing %d of %d.",
                state.list.order,state.list.visible,#snapshot.entries)
            if portalOptions then
                -- Each row has a caption and target, plus any matched art.
                detail = detail .. string.format(" Matched %d button pieces.", #state.list.parts-2*#snapshot.entries)
            end
            Log.support(source.viewKey .. ".sorted",detail)
        end
        if not state.sortButton then buildTools(state,outer) end
        positionTools(state,outer)
    end

    -- Gallery and List are the only two views. When the game cannot
    -- accommodate full-sized cards, leave the list usable and preserve
    -- the player's preference for their next opening.
    local function fitsGallery(outer)
        return outer.width >= 700 and outer.height >= 400
    end

    local function fallbackList(state, outer, header)
        if state.view then
            state.view:closeManager()
            state.view:release()
            state.view.panel.hidden = true
        end
        Frames.restore(state.changes)
        state.changes, state.standard = nil, true
        state.eye:setStandard(true)
        local snapshot = readSource()
        if snapshot.status == "ready" then sortList(state, outer, snapshot) end
        track(state, outer, header)
        present(state)
    end

    local mountGrid
    local function showGrid(state, outer, header, root, snapshot)
        state.standard = false
        snapshot = grow(state, outer, root, snapshot)
        if not snapshot then remove(); return end
        if not fitsGallery(outer) then
            fallbackList(state, outer, header)
            return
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
        local outer, header, _, root = hosts()
        if snapshot.status ~= "ready" or not outer then remove(); return end
        local view = state.view
        clearMarker(state)
        if state.standard then
            listOnly = false
            releaseList(state)
            snapshot = readSource()
            if snapshot.status ~= "ready" then remove(); return end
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
            view.pendingTask,view.pendingOffset = nil,nil
            view:closeManager()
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
            elseif preferences then
                sortList(state, outer, readSource())
            end
        end
        state.eye:setStandard(state.standard)
        track(state, outer, header)
        -- Locating a row is a one-off action, not a change of preference.
        if not locate then remember(state.standard) end
    end

    function self:toggle(owner)
        local ok, err = pcall(toggle, owner or active, false)
        if not ok then fail(err) end
    end

    function self:eye(parent, owner)
        return eyeButton(api, ids, parent, pretty, function() self:toggle(owner) end, owner.live)
    end

    -- Both pickers share a modal. Only its visible owner can draw into it.
    function self:isActive()
        return active ~= nil and not active.suspended
    end

    -- Reuse a search after replacing the grid, but only carry the selected
    -- index forward if the same snapshot still describes the native rows.
    mountGrid = function(state, outer, header, snapshot)
        local old = state.view
        if old then old:destroy() end
        local view = View.new(api, ids, outer, readSource, icons, {
            overlay = header, source = source, locate = function() toggle(state, true) end,
            assignment = assignment, live = state.live, taskOptions = taskOptions, portalOptions = portalOptions,
            recall = function(entry) toggle(state, true, entry) end,
        })
        state.view = view
        if old then
            view.query = old.query
            view.search.content = old.query
        end
        view:update(snapshot)
        if old and view.fingerprint == old.fingerprint and view.shown[old.index] then
            view.index, view.offset = old.index, old.offset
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
        if Log.enabled then
            Log.support(source.viewKey .. ".opened", string.format("%s, %d rows, %d x %d.",
                choice.standard and "Standard list" or "Grid", #snapshot.entries, outer.width, outer.height))
        end
        local state = {header = header, standard = choice.standard or listOnly, changes = changes}
        active = state
        state.live = function() return canUse(state) end
        state.eye = self:eye(header, state)
        state.eye:setStandard(state.standard)
        if not state.standard and not showGrid(state, outer, header, root, snapshot) then return end
        if state.standard then sortList(state, outer, snapshot) end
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
                listOnly, pendingIssue = false, nil
                local changes = active.changes
                if snapshot.status == "ready" and changes and not changes.rejected
                    and not choice.standard then
                    local outer, header, _, root = hosts()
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
            local resizing = active and active.changes and not active.changes.confirmed
            remove()
            -- If restoring the frame immediately fixes the rows, avoid a
            -- resize loop. Independently changing rows can recover normally.
            if resizing and snapshot.status == "changed" and readSource().status == "ready" then
                listOnly = true
            end
            if snapshot.status == "unreadable" then
                Log.error(source.viewKey .. ".read", "Cannot read the list. Using the original interface.", snapshot.mismatch)
            elseif snapshot.status == "changed" then
                return "layout", snapshot.reason, snapshot.mismatch
            end
            if snapshot.status == "closed" then failed, pendingIssue, listOnly = false, nil, false end
            return
        end
        if failed then return end
        local outer, header, _, root = hosts()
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
        local previousEye = active.eye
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
            sortList(active, outer, snapshot)
        else
            if active.changes and not active.changes.rejected and not fitsGallery(outer) then
                Frames.sync(api, active.changes)
            end
            if (active.changes and active.changes.rejected) or not fitsGallery(outer) then
                fallbackList(active, outer, header)
                return
            elseif active.changes and not active.changes.dragging then
                Frames.settle(active.changes)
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
        if previousEye ~= active.eye or view ~= active.view then
            track(active, outer, header)
        end
        present(active)
    end

    function self:update(snapshot)
        local ok, issue, reason, detail = pcall(refresh, snapshot)
        if not ok then fail(issue); return end
        -- Report a mismatch once after two consecutive checks. Clearing
        -- the log does not start a new incident. Recovery or closing does.
        local signature = reason or issue
        if not issue then
            pendingIssue = nil
        elseif not pendingIssue or signature ~= pendingIssue.signature then
            pendingIssue = {signature=signature}
        elseif not pendingIssue.reported then
            pendingIssue.reported = true
            if issue == "layout" then
                Log.warn(source.viewKey .. ".layout",
                    reason or "Unrecognised list layout. Waiting for the original rows.", detail)
            elseif issue == "frame" then
                Log.warn(source.viewKey .. ".frame", "Frame did not match. Keeping the standard list.")
            end
        end
    end

    -- Check a fixed number of handles to detect a new opening or rebuild.
    -- A live click map additionally verifies every target in checkRows.
    local function checkOpening()
        if closing() then return end
        if not api.Interfaces:GetInterface(source.interfaceID) then
            if active or failed or listOnly or pendingIssue then refresh({status="closed"}) end
            return
        end
        if failed then return end
        local replacement = active and replaced(active)
        if active and not replacement and visible(active.eye.layer) and (active.standard or
            (visible(active.view.panel) and visible(active.view.parent)
            and not (active.changes and active.changes.rejected)
            and (active.changes or fitsGallery(active.view.parent)))) then
            active.replacedEye, active.remounted = false, false
            if active.standard then
                -- A partial reset can briefly put two names in one slot.
                -- Restore surviving pairs before reading that intermediate
                -- layout. Keep the user's choice if a fresh scan must wait.
                local invalid = active.list and not List.valid(active.list)
                if invalid then
                    if active.pendingOrder then Sort.change(preferences,active.pendingOrder) end
                    List.restore(active.list)
                    active.list = nil
                end
                if invalid or active.pendingOrder or active.pendingQuery
                    or (active.list and active.list.revision ~= preferences.revision) then
                    refresh(readSource())
                end
                return
            end
            -- Apply a queued action before scrolling. A sort or filter can
            -- reset the offset and change which cards are visible.
            local view = active.view
            if view.pendingTask then view:applyTaskAction() end
            local popup = view.managerWindow
            if popup then
                -- Search and scrolling queue work on the popup. Checkboxes
                -- change the shared revision directly. Refresh both views
                -- here and leave native selection detached until close.
                if popup.pending or popup.revision ~= preferences.revision then refresh(readSource()) end
                return
            end
            if view.pendingOffset then view:applyScroll() end
            if view.appliedRevision ~= preferences.revision then view:update(readSource()) end
            return
        end
        refresh(readSource(), replacement)
    end

    -- Handle any rebuild before moving the frame or validating direct clicks.
    -- A suspended window may still own IDs whose handles are unsafe to read.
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
        failed, pendingIssue, listOnly = false, nil, false
    end
    return self
end

return TaskWindow
