-- Keep native labels, actions and button art together when the player
-- sorts or filters. No action is created or forwarded by this module.
local Model = require("model")
local Sort = require("sort_order")
local Native = require("native_rows")
local PortalOptions = require("portal_options")
local List = {}

-- The caller first checks Model.sameTasks for matching keys and lengths.
-- Locks can change while the labels and their positions stay the same.
function List.sameAvailability(before, after)
    if before.uncertain ~= after.uncertain then return false end
    for i,entry in ipairs(before.entries) do
        if entry.blocked ~= after.entries[i].blocked then return false end
    end
    return true
end

-- Portal Attunement already reserves a prompt and a footer. Pick a Task
-- fills the frame, so inset just its scrolling clip. Rows keep their native
-- coordinates, scrollbar and click handlers. Save relative constraints too.
function List.releaseInset(inset)
    if not inset then return end
    pcall(function()
        local view, source = inset.view, inset.source
        if inset.api.Interfaces:GetComponent(source.interfaceID,source.viewportID) ~= view
            or view.isRestricted ~= false then return end
        if view.y == inset.top then view:SetPos(table.unpack(inset.pos)) end
        if view.height == inset.height then view:SetSize(table.unpack(inset.size)) end
    end)
end

function List.inset(api, source, view)
    local p, s = view.position, view.size
    if not p or not s then return end
    local inset = {api=api, source=source, view=view, top=32, height=view.height-64,
        pos={p.x,p.y,p.xParentPc,p.yParentPc,p.xSelfPc,p.ySelfPc},
        size={s.width,s.height,s.widthParentPc,s.heightParentPc}}
    local ok = pcall(function()
        view:SetSize(view.width,inset.height)
        view:SetPos(0,inset.top)
        assert(view.y == inset.top and view.height == inset.height)
    end)
    if ok then return inset end
    List.releaseInset(inset)
end

local function current(api, part)
    return api.Interfaces:GetComponent(part.interface,part.layer,part.category,part.id) == part.node
        and part.node.isRestricted == false
end

local function matches(api, part)
    local node = part.node
    if not current(api, part) then return false end
    if part.hidden then
        if node.hidden ~= true then return false end
    elseif node.visibleGlobal ~= true then return false end
    if part.artType then return node.type == part.artType end
    return node.content == part.caption
end

local function plan(api, node, x, y, w, h, artType)
    local p = node.position
    local part = {node=node, interface=node.interfaceID, layer=node.staticID, category=node.categoryID, id=node.dynamicID,
        x=x, y=y, w=w, h=h, artType=artType,
        pos={p.x,p.y,p.xParentPc,p.yParentPc,p.xSelfPc,p.ySelfPc}}
    if not artType then part.caption, part.original = node.content, node.content end
    assert(matches(api,part) and node.width == w and node.height == h)
    return part
end

local function verify(state)
    if state.api.Interfaces:GetComponent(state.source.interfaceID,state.source.viewportID) ~= state.area.viewport then return false end
    if state.taskMap and not Native.locksValid(state.taskMap) then return false end
    if state.scroll and state.scroll.view.scrollHeight ~= state.scroll.applied then return false end
    for _, part in ipairs(state.parts) do
        local node = part.node
        if not matches(state.api, part) or node.x ~= part.x or node.y ~= part.y
            or node.width ~= part.w or node.height ~= part.h then return false end
        if part.watchLocks then
            if node.rgba ~= part.rgba or node.enabled ~= part.enabled then return false end
            if part.ops and (node.opConfig and node.opConfig.numOpNames or 0) ~= part.ops then return false end
        end
    end
    for _, item in ipairs(state.art) do
        if not current(state.api, item) or not item.node.hidden then return false end
    end
    return true
end

function List.valid(state)
    local ok, valid = pcall(verify, state)
    return ok and valid
end

-- A refresh may reuse an ID or reset positions before we see the new list.
-- Undo our own writes only, including a partial placement rejected by the client.
function List.restore(state)
    if not state then return end
    for _, item in ipairs(state.art) do
        pcall(function()
            if item.touched and current(state.api,item) and item.node.hidden then item.node.hidden = false end
        end)
    end
    for _, part in ipairs(state.parts) do
        pcall(function()
            if not current(state.api, part) then return end
            local node = part.node
            -- Restore visibility even if this client rejects SetPos again.
            if part.hidden and node.hidden then node.hidden = false end
            if part.renamed and node.content == part.caption then node.content = part.original end
            if part.moved and (not part.placed or (node.x == part.x and node.y == part.y)) then
                node:SetPos(table.unpack(part.pos))
            end
        end)
    end
    local scroll = state.scroll
    if scroll then
        pcall(function()
            local view = scroll.view
            if state.api.Interfaces:GetComponent(state.source.interfaceID, state.source.viewportID) ~= view
                or view.scrollHeight ~= scroll.applied then return end
            local y = view.scrollY == scroll.clamped and scroll.y or view.scrollY
            view:SetScrollSize(scroll.width, scroll.height)
            view:SetScrollPos(scroll.x, y)
        end)
    end
end

-- A disabled bevel left at its old position would darken the wrong
-- choice after sorting. Measure each piece against its original row.
local function rowArt(state, moves, parent, node)
    local x, y = (parent.x or 0) + node.x, (parent.y or 0) + node.y
    local w, h = node.width, node.height
    local cx, cy = x+w/2, y+h/2
    local match
    for _, row in ipairs(moves) do
        if cx >= row.left and cx < row.right and cy >= row.top and cy < row.bottom
            and x >= row.left-4 and x+w <= row.right+4
            and y >= row.top-2 and y+h <= row.bottom+2 then
            if match then return end
            match = row
        end
    end
    if not match then return end
    local art = plan(state.api,node,node.x+match.dx,node.y+match.dy,w,h,node.type)
    art.hide = match.hide
    state.parts[#state.parts+1] = art
end

-- A blank label on the control layer is the game's click target. Only
-- the caption layer may contribute an empty label as passive artwork.
local function passivePart(types, node, captionLayer, decoration)
    local kind = node.type
    if not (decoration or kind == types.CANVAS or kind == types.LAYER or kind == types.PANEL
        or (captionLayer and kind == types.LABEL and node.content == "")) then return false end
    if node.enabled ~= false and not node.clickthrough then return false end
    local ops = node.opConfig
    return not ops or (ops.numOpNames == 0 and (not ops.opBaseName or ops.opBaseName == ""))
end

-- Only examine direct children of the two row layers. The scrollbar,
-- window background and other controls are not part of this layout.
local function planArt(state, slots, moves)
    local api, types, source = state.api, state.api.ComponentType, state.source
    for _, layer in ipairs({source.captionID, source.controlID}) do
        local parent = api.Interfaces:GetComponent(source.interfaceID, layer)
        local children = {}
        parent:IterateDynamicComponents(function(child)
            children[#children+1] = child
            return #children > 2000
        end)
        assert(#children <= 2000)
        for _, node in ipairs(children) do
            local kind = node.isRestricted == false and node.visibleGlobal and node.type
            local art = kind == types.SPRITE or kind == types.RECTANGLE or kind == types.LINE
            if kind and moves and passivePart(types,node,layer == source.captionID,art)
                and node.width and node.width > 0 and node.height and node.height > 0 then
                rowArt(state,moves,parent,node)
            elseif kind and not moves and art
                and node.enabled == false and node.width and node.height and node.x and node.y then
                local cx, cy = node.x + node.width/2, node.y + node.height/2
                for i=state.visible+1,#slots do
                    local slot = slots[i]
                    if node.width <= slot.width+10 and node.height <= slot.height+4
                        and math.abs(cx-slot.x-slot.width/2) < slot.width/2+5
                        and math.abs(cy-slot.y-slot.height/2) < slot.height/2+1.5 then
                        local item = {node=node,interface=source.interfaceID,layer=layer,category=node.categoryID,id=node.dynamicID}
                        if current(api,item) then state.art[#state.art+1] = item end
                        break
                    end
                end
            end
        end
    end
end

local function trimScroll(state, view, last)
    local height = math.max(view.height, last and last.y + last.height + 6 or 0)
    if view.scrollHeight <= height then return end
    local y = math.min(view.scrollY, height - view.height)
    state.scroll = {view=view, x=view.scrollX, y=view.scrollY, width=view.scrollWidth,
        height=view.scrollHeight, clamped=y, applied=height}
    view:SetScrollSize(view.scrollWidth, height)
    view:SetScrollPos(view.scrollX, y)
end

local function place(state, part)
    local node = part.node
    if part.hide then
        state.started, part.hidden = true, true
        node.hidden = true
    elseif part.display then
        state.started, part.renamed = true, true
        part.caption = part.display
        node.content = part.display
    end
    if node.x ~= part.x or node.y ~= part.y then
        state.started, part.moved = true, true
        node:SetPos(part.x, part.y)
        if node.x ~= part.x or node.y ~= part.y then return false end
        part.placed = true
        -- A caption moved from an earlier row can sit behind later sprites.
        if not part.artType and part.layer == state.source.captionID and not part.hide then node:MoveToFront() end
    end
    return true
end

-- Plan the complete list in memory, then move each original caption with
-- its own control. Filtered rows keep unique slots for identity checks.
local function arrange(state, outer, snapshot, options)
    local api = state.api
    local source = state.source
    local map = Native.prepare(api, source, {parent=outer}, snapshot)
    if not map then return false end
    state.area = map.area
    local ordered = Model.filter(snapshot.entries, state.query, options, false, map.locks)
    if snapshot.portal then ordered = PortalOptions.filter(ordered,options,map.locks) end
    state.visible = #ordered
    local shown = {}
    for _, entry in ipairs(ordered) do shown[entry.key] = true end
    -- Give hidden pairs distinct positions too, so snapshot validation
    -- can still detect a replaced row while the filters are active.
    for _, entry in ipairs(snapshot.entries) do
        if not shown[entry.key] then ordered[#ordered+1] = entry end
    end
    local slots = {table.unpack(snapshot.entries)}
    if map.hiddenRows then state.taskMap = map end
    local moves = (snapshot.portal or map.hiddenRows) and {} or nil
    local dx,dy = 0,0
    if snapshot.portal then
        local captions = api.Interfaces:GetComponent(source.interfaceID,source.captionID)
        dx,dy = captions.x,captions.y
    end
    table.sort(slots, function(a,b)
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    for i, entry in ipairs(ordered) do
        local slot = slots[i]
        local category, id = 0, entry.labelID
        if snapshot.portal then
            -- Only flat, independently addressable captions can be moved
            -- safely. Do not detach a nested caption from its parent clip.
            local cat, dynamic = entry.key:match("^645:11:(%d+):(%d+)$")
            if not cat then return false end
            category, id = tonumber(cat), tonumber(dynamic)
        end
        local name = api.Interfaces:GetComponent(source.interfaceID,source.captionID,category,id)
        if not name or name.isRestricted ~= false or name.visibleGlobal ~= true
            or name.type ~= api.ComponentType.LABEL or name.x+dx ~= entry.x or name.y+dy ~= entry.y then return false end
        local original = source.cleanCaption and source.cleanCaption(name.content)
            or name.content:gsub("<[^>]*>", ""):match("^%s*(.-)%s*$")
        if original ~= entry.name then return false end
        local label = plan(api, name, slot.x-dx, slot.y-dy, slot.width, slot.height)
        label.hide = i > state.visible
        local row, target = map.byKey[entry.key], map.byKey[slot.key]
        local button, control
        if row then
            button = row.node
            -- The destination slot may have no button on this account.
            -- Preserve the moving button's own inset in that case.
            local x = target and target.node.x or button.x + slot.x - entry.x
            local y = target and target.node.y or button.y + slot.y - entry.y
            local bounds = target and target.node or button
            control = plan(api, button, x, y, bounds.width, bounds.height)
            control.hide = label.hide or (moves and map.locks[entry.key] ~= nil)
        elseif not map.hiddenRows or not map.locks[entry.key] then
            return false
        end
        if moves or options.hideLocked then
            label.watchLocks, label.rgba, label.enabled = true, name.rgba, name.enabled
            if control then
                control.watchLocks, control.rgba, control.enabled = true, button.rgba, button.enabled
                control.ops = row.ops
            end
        end
        if snapshot.portal then
            -- Snapshot the bounds once. A bevel can have many pieces, so
            -- pairing them should not query the client for every row.
            local x,y = button.x,button.y
            moves[#moves+1] = {
                left=x, top=y, right=x+button.width, bottom=y+button.height,
                dx=label.hide and 0 or control.x-x, dy=label.hide and 0 or control.y-y,
                hide=label.hide,
            }
        elseif moves then
            -- Keep dark task backgrounds together with their captions,
            -- including rows where there is no visible native control.
            moves[#moves+1] = {
                left=entry.x, top=entry.y, right=entry.x+entry.width, bottom=entry.y+entry.height,
                dx=slot.x-entry.x, dy=slot.y-entry.y, hide=label.hide,
            }
        end
        if options.dropThe and Model.displayName(entry,options) ~= entry.name then
            -- Preserve the native colour tags and the untouched action text.
            label.display = label.original:gsub("[Tt][Hh][Ee]%s+", "", 1)
        end
        state.labels[entry.labelID or entry.key] = label
        state.parts[#state.parts+1] = label
        if control then state.parts[#state.parts+1] = control end
    end
    if moves or state.visible < #ordered then planArt(state, slots, moves) end
    for _, part in ipairs(state.parts) do
        if not place(state,part) then return false end
    end
    for _, item in ipairs(state.art) do
        item.touched = true
        item.node.hidden = true
    end
    if state.visible < #ordered then trimScroll(state, map.area.viewport, slots[state.visible]) end
    return verify(state)
end

-- Return the restoration record on success. On failure the second result
-- tells the window whether a native write had already started.
function List.sort(api, outer, snapshot, options, source, query)
    local state = {
        api=api, source=source, query=query, parts={}, labels={}, art={},
        order=Sort.current(options), revision=options.revision, snapshot=snapshot,
    }
    local ok, sorted = pcall(arrange, state, outer, snapshot, options)
    if ok and sorted then return state end
    List.restore(state)
    -- A missing control can arrive on a later frame. A failed write is
    -- different, so tell the window to stop trying for this opening.
    return nil, state.started
end

return List
