-- Pick a Task. Layer 1 supplies captions and layer 0 owns the actual buttons.
-- The display order can change without changing their native identities.
-- The shared window uses hosts() for placement. Snapshots contain plain data.
local Model = require("model")
local INTERFACE = 1761
local Reader = {
    name = "Pick a Task", viewKey = "pickerView", interfaceID = INTERFACE,
    outerID = 4, borderID = 7, title = {INTERFACE, 7, 0, 14},
    captionID = 1, controlID = 0, viewportID = 5,
}

-- Compare the snapshot, the button and its visible label using the same
-- spelling. Preserve internal spaces because they are part of the task name.
function Reader.cleanCaption(text)
    assert(type(text) == "string", "Missing native label text")
    return (text:gsub("<[^>]*>", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function hasParent(component, staticID)
    local parent = component.parent
    return parent and parent.interfaceID == INTERFACE and parent.staticID == staticID
end

-- On reopen the game can lay out the two columns at the expanded width.
-- The labels and the viewport do not necessarily resize on the same draw.
-- Wide labels in the first column alone can also be a single-column list.
-- The observed task rows are 20 units tall on a 23-unit pitch. Reject an
-- unfamiliar layout so the original list stays in control after a UI change.
local function rowLayout(x, y, w, h, viewportWidth)
    if type(x) ~= "number" or type(y) ~= "number" or type(w) ~= "number" or h ~= 20 then return end
    local pitch = w + 10
    if y >= 10 and (y - 10) % 23 == 0 then
        if w >= 460 and w <= 480 and (x == 8 or math.abs(x - 8 - pitch) <= 3) then
            return "wide", x == 8 and "left" or "right"
        end
        if (w == 230 or pitch * 2 == viewportWidth) and (x == 8 or x == 8 + pitch) then
            return "paired", x == 8 and "left" or "right"
        end
    end
    if x < 0 or x > 12 or y < 0 or y % 23 > 14 or w < 360 then return end
    if (w >= 460 and w <= 480) or (w >= viewportWidth - 20 and w <= viewportWidth) then
        return "single", "single"
    end
end

-- Only these fixed explanations can be persisted. Never put a caption,
-- player-provided string or exception in the sidebar's saved history.
local function changed(reason, detail)
    return {status = "changed", entries = {}, reason = reason, mismatch = detail}
end

-- The X can hide the root before the client unloads 1761. Check the
-- outer layers in order before looking up any dynamic child or caption.
function Reader.windowState(api)
    local interfaces = api.Interfaces
    if not interfaces:GetInterface(INTERFACE) then return "closed" end
    local root = interfaces:GetComponent(INTERFACE, 2)
    if not root or root.visibleGlobal ~= true then return "hidden" end
    local header = interfaces:GetComponent(INTERFACE, Reader.borderID)
    if not header or header.visibleGlobal ~= true then return "hidden" end
    local viewport = interfaces:GetComponent(INTERFACE, Reader.viewportID)
    if not viewport or viewport.visibleGlobal ~= true then return "hidden" end
    local outer = viewport.parent
    if not outer or outer.visibleGlobal ~= true then return "hidden" end
    local content = interfaces:GetComponent(INTERFACE, 1)
    if not content or content.visibleGlobal ~= true then return "hidden" end
    local title = interfaces:GetComponent(table.unpack(Reader.title))
    if not title or title.visibleGlobal ~= true then return "hidden" end
    return "open", root, header, viewport, content, title
end

-- A successful read contains one record per original caption. The key
-- identifies that caption within the current opening, even after sorting.
local function inspect(api, list)
    local status, root, _, viewport, content, title = Reader.windowState(api)
    if status ~= "open" then return {status = "closed", hidden = status == "hidden", entries = {}} end
    if root.isRestricted ~= false or content.isRestricted ~= false or viewport.isRestricted ~= false
        or title.isRestricted ~= false then
        return changed("Task list or title is restricted.")
    end
    if root.type ~= api.ComponentType.LAYER or content.type ~= api.ComponentType.LAYER
        or viewport.type ~= api.ComponentType.LAYER or title.type ~= api.ComponentType.LABEL
        or not hasParent(content, 5) or not hasParent(viewport, 4) or not hasParent(title, 7) then
        return changed("Task list layers have changed.")
    end
    if Reader.cleanCaption(title.content):lower() ~= "pick a task" then return changed("Task title did not match.") end

    local entries, seenIDs, seenNames, occupied = {}, {}, {}, {}
    local layout, firstX, rightX, rowWidth, offset
    local viewportWidth = viewport.width
    -- As in the portal reader, collect handles only. The native iterator
    -- can stop on a callback error without propagating it to Reader.read.
    -- Reading properties afterwards prevents accepting a truncated list.
    local children = {}
    content:IterateDynamicComponents(function(child)
        children[#children+1] = child
        return #children > 2000
    end)
    if #children > 2000 then return changed("Task list exceeded the component limit.") end
    local function consider(child)
        if child.type ~= api.ComponentType.LABEL then return end
        if child.isRestricted ~= false then return end
        -- Standard view can shorten or hide a verified label. Keep the
        -- original identity available to Manage until the list is restored.
        -- An ID reused by a replacement component is never enough.
        local part = list and list.labels[child.dynamicID]
        if part and part.node ~= child then part = nil end
        if child.visibleGlobal ~= true and not (part and part.hidden and child.hidden) then return end
        local content = child.content
        if part and part.renamed and content == part.caption then content = part.original end
        local name = Reader.cleanCaption(content)
        if name == "" then return end
        local dynamicID, x, y = child.dynamicID, child.x, child.y
        local w, h = child.width, child.height
        local format, column = rowLayout(x, y, w, h, viewportWidth)
        -- These checks identify the observed name slots, not server option IDs.
        -- A new boss in the same row format is accepted without a catalogue update.
        if child.interfaceID ~= INTERFACE or child.staticID ~= 1 or child.categoryID ~= 0
            or not hasParent(child, 1) or type(dynamicID) ~= "number"
            or dynamicID < 9 or dynamicID % 11 ~= 9 or #name > 120 or name:find("[%c]") then
            return changed("Unexpected task label or slot.")
        end
        if seenIDs[dynamicID] or seenNames[name:lower()] then
            return changed("Duplicate task labels or slots.")
        end
        if not format or (column == "right" and rightX and x ~= rightX)
            or (layout and (layout ~= format or w ~= rowWidth or y % 23 ~= offset
            or (layout == "single" and x ~= firstX))) then
            return changed("Task row sizes or positions did not match.",
                "label " .. dynamicID .. " at " .. tostring(x) .. "," .. tostring(y)
                .. " size " .. tostring(w) .. " x " .. tostring(h) .. " viewport " .. tostring(viewportWidth))
        end
        if column == "right" then rightX = x end
        layout, firstX, rowWidth, offset = format, x, w, y % 23
        local position = x .. "," .. y
        if occupied[position] then return changed("Task rows overlap.") end
        occupied[position] = true
        seenIDs[dynamicID], seenNames[name:lower()] = true, true
        entries[#entries + 1] = {
            key = INTERFACE .. ":1:0:" .. dynamicID,
            labelID = dynamicID,
            name = name,
            muted = Model.muted(content, child.rgba),
            x = x, y = y, width = w, height = h,
            row = (y - offset) / 23 + 1,
            column = column,
        }
    end
    for _, child in ipairs(children) do
        local problem = consider(child)
        if problem then return problem end
    end
    if #entries == 0 then return { status = "empty", entries = {} } end
    if layout == "wide" then
        layout = rightX and "paired" or "single"
        if not rightX then
            for _,entry in ipairs(entries) do entry.column = "single" end
        end
    end
    -- Iteration order can change on a rebuild. A stable key order lets the
    -- window compare snapshots before and after it resizes the viewport.
    Model.markMuted(entries, "Locked")
    table.sort(entries, function(a, b) return a.key < b.key end)
    return { status = "ready", entries = entries, layout = layout }
end

-- A stale handle invalidates the entire snapshot. Never expose the subset
-- collected before a close or rebuild interrupted the scan.
function Reader.read(api, list)
    local ok, snapshot = pcall(inspect, api, list)
    if not ok then return { status = "unreadable", entries = {}, mismatch = tostring(snapshot) } end
    return snapshot
end

-- Reader has checked the title and label slots. Validate the surrounding
-- chrome relative to the current window, including after it grows.
function Reader.hosts(api, inset)
    local function layer(id, parent)
        local node = api.Interfaces:GetComponent(INTERFACE, id)
        if not node or node.type ~= api.ComponentType.LAYER or node.isRestricted ~= false
            or node.visibleGlobal ~= true or node.interfaceID ~= INTERFACE or node.staticID ~= id then return end
        if parent and (not node.parent or node.parent.interfaceID ~= INTERFACE
            or node.parent.staticID ~= parent) then return end
        return node
    end
    local root, outer = layer(2), layer(4, 2)
    local header, viewport = layer(7, 2), layer(5, 4)
    if not root or not outer or not header or not viewport then return end
    local toolbar = inset and inset.view == viewport and viewport.y == inset.top
        and viewport.height == inset.height
    if header.x ~= 0 or header.y ~= 0 or header.width ~= root.width
        or header.height < outer.y + outer.height
        or outer.y < 28 or outer.y > 44 or outer.x < 0 or outer.x > 16
        or outer.width < 400 or outer.height < 180
        or outer.x + outer.width > root.width or outer.y + outer.height > root.height
        or viewport.x ~= 0 or (not toolbar and (viewport.y ~= 0 or viewport.height ~= outer.height))
        or viewport.width > outer.width or viewport.width < outer.width - 32 then return end
    return outer, header, viewport, root
end

return Reader
