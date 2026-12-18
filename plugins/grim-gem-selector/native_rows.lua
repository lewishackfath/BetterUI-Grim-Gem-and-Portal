-- Reflow only the game's existing 2D row controls. There is no click
-- forwarding, op invocation or use of display indices as game option IDs.
local Model = require("model")
local Log = require("diagnostics")
local Native = {}

local function requireMatch(condition, message)
    if not condition then error(message, 0) end
end

-- Work inside the original scrolling clip. In particular, War's portal
-- has a prompt above this rectangle and a sort dropdown below it.
local function bounds(api, source, outer)
    local viewport = api.Interfaces:GetComponent(source.interfaceID, source.viewportID)
    local layer = api.Interfaces:GetComponent(source.interfaceID, source.controlID)
    if not viewport or not layer or layer.type ~= api.ComponentType.LAYER or layer.isRestricted ~= false
        or not layer.visibleGlobal or not layer.parent or layer.parent.staticID ~= source.viewportID
        or layer.parent.interfaceID ~= source.interfaceID or layer.x ~= 0 or layer.y ~= 0
        or layer.staticID ~= source.controlID or layer.interfaceID ~= source.interfaceID
        or viewport.isRestricted ~= false or not viewport.visibleGlobal then
        return nil, "check layer " .. source.controlID .. " and viewport " .. source.viewportID
    end
    local origin, base = viewport.xyGlobal, outer.xyGlobal
    if not origin or not base then return nil, "missing viewport coordinates" end
    local x, y = math.floor(origin.x - base.x), math.floor(origin.y - base.y)
    if x < 0 or y < 0 or x + viewport.width > outer.width or y + viewport.height > outer.height
        or viewport.height < 100 or viewport.width < 260 then
        return nil, "unexpected viewport " .. x .. "," .. y .. " " .. viewport.width .. "x" .. viewport.height
    end
    return {x=x, y=y, width=viewport.width, height=viewport.height, layer=layer, viewport=viewport}
end

-- The client may replace a component between lookups. A failed read
-- leaves the caller without a safe rectangle for direct selection.
function Native.bounds(api, source, outer)
    local ok, result, reason = pcall(bounds, api, source, outer)
    if ok then return result, reason end
    return nil, tostring(result)
end

-- The client can catch a Lua error inside its iterator and stop the scan
-- without propagating the error to our pcall. Only collect handles there.
local function childrenOf(layer)
    local children = {}
    layer:IterateDynamicComponents(function(child)
        children[#children + 1] = child
        return #children > 2000
    end)
    requireMatch(#children <= 2000, "control scan limit reached")
    return children
end

local function kindName(types, kind)
    for _, name in ipairs({"LABEL", "SPRITE", "RECTANGLE", "LINE", "MODEL", "LAYER", "BUTTON"}) do
        if types[name] == kind then return name .. "(" .. tostring(kind) .. ")" end
    end
    return "type " .. tostring(kind)
end

local function passiveArt(types, node)
    local kind = node.type
    if kind ~= types.SPRITE and kind ~= types.RECTANGLE and kind ~= types.LINE then return false end
    if node.enabled ~= false then return false end
    local ops = node.opConfig
    return ops and ops.numOpNames == 0 and (ops.opBaseName == nil or ops.opBaseName == "")
end

local function taskMatches(entry, x, y, w, h)
    return math.abs(entry.x-x) <= 12 and math.abs(entry.y-y) <= 4
        and math.abs(entry.x+entry.width-x-w) <= 12
        and math.abs(entry.y+entry.height-y-h) <= 4
end

-- Match the original geometry, never IDs or the order of the sorted grid.
local function rowAt(source, node, entries)
    local x, y, w, h = node.x, node.y, node.width, node.height
    local matches = source.matchesControl or taskMatches
    local match, nearest, distance
    for _, entry in ipairs(entries) do
        if matches(entry,x,y,w,h) then
            if match then return nil, "ambiguous position" end
            match = entry
        end
        -- Diagnostic only. Never substitute a nearby caption for a match.
        local d = math.abs(entry.x-x) + math.abs(entry.y-y)
        if not distance or d < distance then nearest, distance = entry, d end
    end
    if not match and nearest then
        return nil, string.format("unmatched position (nearest caption at %d,%d %dx%d)",
            nearest.x, nearest.y, nearest.width, nearest.height)
    end
    return match
end

local function classify(source, types, node, entries)
    if node.interfaceID ~= source.interfaceID or node.staticID ~= source.controlID then
        return nil, "different static owner"
    end
    local parent = node.parent or node.parentStatic
    if not parent or parent.staticID ~= source.controlID or parent.interfaceID ~= source.interfaceID then
        return nil, "different parent"
    end
    if passiveArt(types, node) then return nil end
    if node.type ~= types.LABEL then return nil, "unexpected interactive or unknown child" end
    local match, issue = rowAt(source, node, entries)
    if not match then return nil, issue end
    local caption = node.content
    if type(caption) ~= "string" then return nil, "unreadable caption" end
    caption = source.cleanCaption(caption)
    if caption ~= "" and caption ~= match.name then return nil, "different caption" end
    return match
end

-- A native label may have enabled=false even on a working button. Only
-- treat a missing flag/action as a veto when its peers use that signal.
local function actionCount(node)
    local ops = node.opConfig
    return ops and ops.numOpNames or 0
end

-- Pick a Task can keep the caption but hide the click label or put a
-- disabled plate in its place. A missing button alone can also mean the
-- list is still loading. Require evidence for every gap and never move a
-- hidden control or give an unmatched caption a target.
local function taskLocks(state, entries, byKey, hidden)
    local covered, unplaced = {}, 0
    for _, row in ipairs(hidden) do
        local node = row.node
        if node.width == 0 or node.height == 0 or (node.x == 0 and node.y == 0) then
            -- A collapsed label has no reliable geometry. It can account
            -- for a gap only if the full set of labels is present.
            unplaced = unplaced + 1
        else
            local entry = rowAt(state.source, node, entries)
            if not entry or byKey[entry.key] or covered[entry.key] then return false end
            covered[entry.key] = true
        end
    end
    for _, node in ipairs(state.decoration) do
        if node.width and node.width > 0 and node.height and node.height > 0 then
            local entry = rowAt(state.source, node, entries)
            if entry and not byKey[entry.key] then covered[entry.key] = true end
        end
    end
    local gaps = 0
    for _, entry in ipairs(entries) do
        if not byKey[entry.key] then
            state.locks[entry.key] = "Locked"
            if not covered[entry.key] then gaps = gaps + 1 end
        end
    end
    if gaps > 0 and (gaps > unplaced or #hidden + #state.rows ~= #entries) then return false end
    state.hiddenRows = hidden
    return true
end

-- Build a complete map before changing any geometry. Save each original
-- handle and relative layout so restore() can undo even a partial placement.
local function identify(state, entries)
    local types, source = state.api.ComponentType, state.source
    local children = childrenOf(state.area.layer)
    local byKey, kinds, issues, hidden = {}, {}, {}, {}
    for _, node in ipairs(children) do
        if node.isRestricted ~= false then
            issues[#issues + 1] = "restricted control"
        elseif node.visibleGlobal == true then
            local kind = kindName(types, node.type)
            kinds[kind] = (kinds[kind] or 0) + 1
            local match, issue = classify(source, types, node, entries)
            if match and byKey[match.key] then issue = "duplicate position" end
            if issue then
                issues[#issues + 1] = string.format("%s %s id=%s:%s at %s,%s %sx%s enabled=%s",
                    issue, kind, tostring(node.categoryID), tostring(node.dynamicID),
                    tostring(node.x), tostring(node.y), tostring(node.width), tostring(node.height),
                    tostring(node.enabled))
            elseif match then
                local p, s = node.position, node.size
                local record = {
                    node=node, key=match.key, id=node.dynamicID, category=node.categoryID, caption=node.content,
                    blocked=match.blocked,
                    pos={p.x,p.y,p.xParentPc,p.yParentPc,p.xSelfPc,p.ySelfPc},
                    size={s.width,s.height,s.widthParentPc,s.heightParentPc},
                }
                record.enabled, record.ops = node.enabled, actionCount(node)
                if record.enabled then state.hasEnabled = true end
                if record.ops > 0 then state.hasOps = true end
                byKey[match.key] = record
                state.rows[#state.rows+1] = record
            else
                state.decoration[#state.decoration + 1] = node
            end
        elseif not state.portal and node.visibleGlobal == false and node.type == types.LABEL
            and node.interfaceID == source.interfaceID and node.staticID == source.controlID then
            hidden[#hidden+1] = {node=node, category=node.categoryID, id=node.dynamicID}
        end
    end

    local counts = {}
    for name, n in pairs(kinds) do counts[#counts + 1] = name .. "=" .. n end
    table.sort(counts)
    state.summary = string.format("layer %d scanned=%d %s decoration=%d", source.controlID,
        #children, table.concat(counts, " "), #state.decoration)
    local complete = #state.rows == #entries
    if not complete and not state.portal and #issues == 0 then
        complete = taskLocks(state, entries, byKey, hidden)
        if complete then
            state.childCount = #children
            state.labelCount = #hidden + #state.rows
        end
    end
    if #issues > 0 or not complete then
        -- Detailed issue strings stay in memory. Counts can explain a
        -- preview-only grid without collecting captions or client errors.
        if Log.enabled then
            Log.support(source.viewKey .. ".scan", string.format(
                "Layer %d, scanned %d, matched %d/%d, hidden labels %d, art %d, issues %d.",
                source.controlID, #children, #state.rows, #entries, #hidden, #state.decoration, #issues))
        end
        -- Some clients populate the click layer a frame after the names.
        -- Only a short, otherwise clean scan can be retried automatically.
        state.incomplete = #issues == 0 and #state.rows < #entries
        return nil, string.format("%d/%d matched, %s, issues=%d", #state.rows, #entries,
            state.summary, #issues) .. (issues[1] and ", " .. issues[1] or "")
    end
    for _, row in ipairs(state.rows) do
        if (state.hasEnabled and not row.enabled) or (state.hasOps and row.ops == 0) then
            row.blocked = row.blocked or (state.portal and "Unavailable" or "Locked")
        end
        state.locks[row.key] = row.blocked
    end
    return byKey
end

local function current(state, row)
    return state.api.Interfaces:GetComponent(state.source.interfaceID, state.source.controlID,
        row.category, row.id)
end

-- The client may unlock a task without changing any captions. Check that
-- originally hidden controls are still the same hidden components.
function Native.locksValid(state)
    if not state.hiddenRows then return true end
    local live = childrenOf(state.area.layer)
    if #live ~= state.childCount then return false end
    local labels = 0
    for _, node in ipairs(live) do
        if node.isRestricted ~= false then return false end
        if node.type == state.api.ComponentType.LABEL then labels = labels + 1 end
    end
    if labels ~= state.labelCount then return false end
    for _, row in ipairs(state.hiddenRows) do
        local node = current(state, row)
        if node ~= row.node or node.isRestricted ~= false or node.visibleGlobal ~= false then return false end
    end
    return true
end

local function atTarget(row)
    local node = row.node
    return node.width == row.w and node.height == row.h
        and (not row.x or (node.x == row.x and node.y == row.y))
end

-- Restore relative as well as absolute layout values, even after a partial
-- failure. A fresh client-created row with a recycled ID owns its own layout.
function Native.restore(state)
    if not state then return end
    for _, row in ipairs(state.rows) do
        if row.touched then
            pcall(function()
                local node = row.node
                if current(state, row) ~= node or node.isRestricted ~= false then return end
                if not row.placed or (node.width == row.w and node.height == row.h) then
                    pcall(function() node:SetSize(table.unpack(row.size)) end)
                end
                if row.x and (not row.placed or (node.x == row.x and node.y == row.y)) then
                    node:SetPos(table.unpack(row.pos))
                end
            end)
        end
    end
    if state.scroll then
        pcall(function()
            local view, old = state.area.viewport, state.scroll
            if state.api.Interfaces:GetComponent(state.source.interfaceID, state.source.viewportID) ~= view
                or view.isRestricted ~= false then return end
            if state.locked and (view.scrollWidth ~= 0 or view.scrollHeight ~= 0) then return end
            view:SetScrollSize(old.width, old.height)
            view:SetScrollPos(old.x, old.y)
        end)
    end
end

-- Called after placement and on each draw with direct selection active.
-- The caption list can stay unchanged while the client swaps the controls
-- underneath it. A changed handle, action count or rectangle invalidates it.
local function verify(state)
    local a = state.area
    local live = bounds(state.api, state.source, state.parent)
    if not live or live.layer ~= a.layer or live.viewport ~= a.viewport or live.x ~= a.x
        or live.y ~= a.y or live.width ~= a.width or live.height ~= a.height
        or a.viewport.scrollX ~= 0 or a.viewport.scrollY ~= 0
        or a.viewport.scrollHeight > a.height or a.viewport.scrollWidth > a.width
        or a.layer.scrollX ~= 0 or a.layer.scrollY ~= 0 then return false end
    if not Native.locksValid(state) then return false end
    for _, row in ipairs(state.rows) do
        if current(state,row) ~= row.node or row.node.isRestricted ~= false
            or row.node.type ~= state.api.ComponentType.LABEL or row.node.content ~= row.caption
            or row.node.enabled ~= row.enabled or actionCount(row.node) ~= row.ops
            or not atTarget(row)
            or (row.x and (not row.node.visibleGlobal or row.x + row.w > a.layer.width
            or row.y + row.h > a.layer.height)) then return false end
    end
    for _, node in ipairs(state.decoration) do
        if node.isRestricted ~= false or not passiveArt(state.api.ComponentType, node) then return false end
    end
    return true
end

-- A stale handle and a mismatched row both invalidate the entire click map.
function Native.valid(state)
    local ok, valid = pcall(verify, state)
    return ok and valid
end

local function target(area, left, top, w, h)
    local x, y = left - area.x, top - area.y
    requireMatch(x >= 0 and y >= 0 and w > 0 and h > 0 and x+w <= area.width
        and y+h <= area.height, "target outside original viewport")
    return {x=x, y=y, w=w, h=h}
end

local function place(row, rect)
    row.touched, row.placed = true, false
    row.x, row.y = rect and rect.x, rect and rect.y
    row.w, row.h = rect and rect.w or 0, rect and rect.h or 0
    if rect then row.node:SetPos(row.x, row.y) end
    row.node:SetSize(row.w,row.h)
    requireMatch(atTarget(row), "client rejected control layout")
    row.placed = true
end

-- There is only one native control per boss. When both the card and
-- shortcut are visible, move that same control on pointer entry/exit.
-- The click itself always belongs to the game.
function Native.focusPrevious(state, over)
    local link = state.shortcut
    if not link or not link.card or link.atButton == over then return true end
    local ok = pcall(place, link.row, over and link.button or link.card)
    if not ok or not Native.valid(state) then return false end
    link.atButton = over
    return true
end

-- Plan before writing. First match the complete native list, then map
-- just the visible parts of cards inside the viewport. Record every touched
-- control so a rejected size or a late rebuild can be rolled back.
local function arrange(state, view, shortcut)
    local a, g = state.area, view.geometry
    local viewport = a.viewport
    local byKey = state.byKey
    for _, row in ipairs(state.rows) do
        requireMatch(current(state,row) == row.node, "control lookup changed")
    end
    for _, slot in ipairs(view.slots) do
        if slot.number then
            local entry = view.shown[slot.number]
            local row = byKey[entry.key]
            if row then
                requireMatch(not row.card, "stale card")
                if not row.blocked then
                    row.card = target(a, slot.left, slot.top, g.cardWidth, slot.height)
                end
                row.name = entry.name
                row.slot = slot
            else
                requireMatch(slot.blocked and state.locks[entry.key] == "Locked", "unverified task")
            end
        end
    end
    if shortcut and view.lastTask then
        local entry = view.lastTask
        local row = byKey[entry.key]
        requireMatch(row and not row.blocked and (not row.name or row.name == entry.name),
            "previous assignment changed")
        row.name = entry.name
        local button = target(a, shortcut.left, shortcut.top, shortcut.w, shortcut.h)
        state.shortcut = {row=row, card=row.card, button=button,
            atButton=not row.card or shortcut.hovered == true}
    end
    -- The grid controls scrolling while the original viewport stays fixed. A
    -- wheel event must never move a different game button under a card.
    if viewport.scrollHeight > a.height or viewport.scrollWidth > a.width
        or viewport.scrollX ~= 0 or viewport.scrollY ~= 0 then
        state.scroll = {width=viewport.scrollWidth, height=viewport.scrollHeight,
            x=viewport.scrollX, y=viewport.scrollY}
        viewport:SetScrollPos(0,0)
        viewport:SetScrollSize(0,0)
        requireMatch(viewport.scrollWidth == 0 and viewport.scrollHeight == 0, "scroll region changed")
        state.locked = true
    end
    for _, row in ipairs(state.rows) do
        -- Offscreen and unavailable controls have no hit area. Never change a control's
        -- enabled state, visibility, operations or event handlers.
        local link = state.shortcut
        place(row, link and link.row == row and link.atButton and link.button or row.card)
    end
    requireMatch(verify(state), "control positions changed")
    requireMatch(Model.fingerprint(state.source.read(state.api)) == view.fingerprint, "list rebuilt")
end

-- Discover locks across the entire list before filtering it.
-- No native write occurs until all controls match and the view is drawn.
function Native.prepare(api, source, view, snapshot)
    if snapshot.uncertain then
        Log.support("portal.attunement", "Cannot confirm both portal destinations.")
        return nil, "Cannot confirm both portal destinations."
    end
    local area, reason = Native.bounds(api,source,view.parent)
    if not area then return nil, reason end
    local state = {api=api, source=source, parent=view.parent, rows={}, decoration={}, area=area,
        portal=snapshot.portal, locks={}}
    local ok, byKey, issue = pcall(identify, state, snapshot.entries)
    if not ok then return nil, tostring(byKey) end
    if not byKey then return nil, issue, state.incomplete end
    state.byKey = byKey
    return state
end

-- Attach only a prepared map. A partial failure must undo every touched
-- control and the viewport scroll changes before the Gallery accepts input.
function Native.attach(state, view, shortcut)
    local ok, err = pcall(arrange, state, view, shortcut)
    if ok then return true end
    Native.restore(state)
    return false, tostring(err) .. ", " .. state.summary
end

return Native
