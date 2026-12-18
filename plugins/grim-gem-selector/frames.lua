-- Only resize the verified frames that constrain the finder surfaces.
-- Neither the shared screen nor the Plugin Hub itself is a resize target.
local Frames = {}
local Drag = require("drag")
local Log = require("diagnostics")

local function layer(api, node, interfaceID, staticID)
    return node and node.interfaceID == interfaceID and node.staticID == staticID
        and node.type == api.ComponentType.LAYER and node.visibleGlobal == true
        and node.isRestricted == false and node.width > 0 and node.height > 0
end

-- Both pickers share this HUD hierarchy. The content (781) and modal (778)
-- can be resized. Their parent (768) only supplies the available bounds.
local function taskFrame(api, root)
    local content = root.parent
    if not layer(api, content, 1477, 781) then return end
    local modal = content.parent
    if not layer(api, modal, 1477, 778) or not layer(api, modal.parent, 1477, 768) then return end
    return modal, content
end

local function settingsFrame(api, host)
    -- The ready event can supply a dynamic child of the settings list.
    local node = host
    for _ = 1, 8 do
        if not node then return end
        if layer(api, node, 1607, 2) and layer(api, node.parent, 1604, 19) then
            return node
        end
        node = node.parent
    end
end

-- Save layout offsets and percentages, not just the current pixel count.
local function resize(changes, node, width, height, dialogClip)
    if node.width == width and node.height == height then return end
    local size = node.size
    local change = {node = node, width = width, height = height, dialogClip = dialogClip,
        w = size and size.width or node.width, h = size and size.height or node.height,
        pw = size and size.widthParentPc or 0, ph = size and size.heightParentPc or 0}
    changes[#changes+1] = change
    node:SetSize(width, height)
    -- A clamped or ignored outer frame could clip a larger inner one.
    change.width, change.height = node.width, node.height
    if change.width ~= width or change.height ~= height then
        if change.width == change.w and change.height == change.h and change.pw == 0 and change.ph == 0 then
            changes[#changes] = nil
        end
        error("client limited the frame size", 0)
    end
end

-- Undo edits in reverse order. A detached dialog can leave its shared
-- modal alive, so check ownership before touching any of its handles.
function Frames.restore(changes, detached)
    if not changes then return end
    -- Unsubscribe before restoring, including when the eye reveals the list.
    changes.stopped = true
    -- The top-level HUD may also disappear during logout or a full UI
    -- rebuild. Never unsubscribe or write through a retired modal handle.
    if changes.ownsModal then
        local ok, current = pcall(changes.ownsModal)
        if not ok or not current then return end
    end
    if changes.dragging then Drag.restore(changes) end
    for _, node in ipairs(changes.listeners or {}) do
        pcall(function() node:Unsubscribe(changes.hook, "grim-gem-size") end)
    end
    if detached and changes.frame then
        -- During a native close the HUD can outlive the dialog but already
        -- be hidden. Do not force a layout pass through that closing modal.
        local ok, shown = pcall(function()
            return changes.frame.visibleGlobal and changes.content.visibleGlobal
        end)
        if not ok or not shown then return end
    end
    local shifted = changes.shifted
    if shifted then
        pcall(function()
            local pos = shifted.frame.position
            if pos.x == shifted.x and pos.y == shifted.y then
                shifted.frame:SetPos(table.unpack(shifted.original))
            end
        end)
    end
    for i = #changes, 1, -1 do
        local change = changes[i]
        -- An unrelated dialog might have already replaced or resized this frame.
        pcall(function()
            if detached and change.dialogClip then return end
            local node = change.node
            if node.width == change.width and node.height == change.height then
                node:SetSize(change.w, change.h, change.pw, change.ph)
            end
        end)
    end
end

-- A native move can shrink only the clipping layer while leaving the
-- surrounding modal at full size. Record its original layout just once.
local function repairClip(api, changes, clip)
    local node = clip.node
    if node.width >= clip.w and node.height >= clip.h then return end
    if not layer(api, node, changes.interfaceID, clip.id) then return end
    if node ~= changes.root and not layer(api, node.parent, changes.interfaceID, changes.rootID) then return end
    if not clip.saved then
        resize(changes, node, clip.w, clip.h, true)
        clip.saved = true
    else
        node:SetSize(clip.w, clip.h)
    end
end

local function enforce(api, changes)
    -- Resize callbacks can run during teardown before Draw sees the close.
    -- Revalidate even on the fast path, before reading cached clip sizes.
    if changes.dragging and changes.windowState and changes.windowState(api) ~= "open" then return end
    if changes.ownsModal and not changes.ownsModal() then
        changes.rejected = true
        return
    end
    if not api.Interfaces:GetInterface(changes.interfaceID) then return end
    for _, clip in ipairs(changes.clips) do
        if api.Interfaces:GetComponent(changes.interfaceID, clip.id) ~= clip.node then return end
    end
    local frame, content = changes.frame, changes.content
    if frame.width == changes.fw and frame.height == changes.fh
        and content.width == changes.cw and content.height == changes.ch then
        local clipped = false
        for _, clip in ipairs(changes.clips) do
            if clip.node.width < clip.w or clip.node.height < clip.h then clipped = true; break end
        end
        if not clipped then return end
    end
    local root = changes.root
    if not layer(api, root, changes.interfaceID, changes.rootID) or not taskFrame(api, root) then return end
    local bounds = frame.parent
    if bounds.width < changes.fw or bounds.height < changes.fh then
        changes.rejected = true
        return
    end
    -- Bound repeated events from a client that keeps overriding our resize.
    changes.repairs = changes.repairs + 1
    if changes.repairs > 4 then changes.rejected = true; return end
    if frame.width ~= changes.fw or frame.height ~= changes.fh then
        frame:SetSize(changes.fw, changes.fh)
    end
    if content.width ~= changes.cw or content.height ~= changes.ch then
        content:SetSize(changes.cw, changes.ch)
    end
    for _, clip in ipairs(changes.clips) do repairClip(api, changes, clip) end
    if frame.width ~= changes.fw or frame.height ~= changes.fh
        or content.width ~= changes.cw or content.height ~= changes.ch then changes.rejected = true end
end

-- Resizing a component can trigger another resize callback immediately.
-- Skip re-entry and let the window owner handle any rejected resize.
function Frames.sync(api, changes)
    if not changes or changes.stopped or changes.busy or changes.rejected then return end
    changes.busy = true
    local ok = pcall(enforce, api, changes)
    changes.busy = false
    if not ok then changes.rejected = true end
end

local function watch(api, changes, frame, content)
    changes.frame, changes.content = frame, content
    local function ownsModal()
        return api.Interfaces:GetComponent(1477, 778) == frame
            and api.Interfaces:GetComponent(1477, 781) == content
    end
    -- Only rely on identity comparison if this client round-trips the
    -- known-good handles at mount time.
    local ok, matched = pcall(ownsModal)
    if ok and matched then changes.ownsModal = ownsModal end
    changes.fw, changes.fh = frame.width, frame.height
    changes.cw, changes.ch = content.width, content.height
    changes.hook, changes.listeners, changes.repairs = api.Hook.ONRESIZE, {}, 0
    for _, node in ipairs({frame, content}) do
        -- An idle resize can be the start of a native X close. Never write
        -- back synchronously in that case. Draw and Logic repair live frames.
        if node.Subscribe and node.Unsubscribe then
            local ok = pcall(function()
                node:Subscribe(changes.hook, "grim-gem-size", function()
                    if changes.dragging then Frames.sync(api, changes) end
                end)
            end)
            if ok then changes.listeners[#changes.listeners+1] = node end
        end
    end
end

-- Keep the user's drop location unless it would put the larger window
-- outside the game area. Preserve the client's relative positioning mode.
local function keepInside(changes, frame, bounds)
    if not frame.x or not frame.y then return end
    local dx = math.max(0, math.min(frame.x, bounds.width - frame.width)) - frame.x
    local dy = math.max(0, math.min(frame.y, bounds.height - frame.height)) - frame.y
    if dx == 0 and dy == 0 then return end
    local p = frame.position
    local x, y = p.x + dx, p.y + dy
    changes.shifted = {frame = frame, x = x, y = y,
        original = {p.x, p.y, p.xParentPc, p.yParentPc, p.xSelfPc, p.ySelfPc}}
    frame:SetPos(x, y, p.xParentPc, p.yParentPc, p.xSelfPc, p.ySelfPc)
end

-- Native layout runs between the two events. A logic-only correction
-- comes too late for a reset in the same rendered frame.
function Frames.draw(api, ids, changes)
    if changes.stopped or changes.rejected then return end
    changes.repairs = 0
    Frames.sync(api, changes)
    if changes.rejected or changes.guideError or not Drag then return end
    local ok, err = pcall(Drag.draw, api, ids, changes, keepInside)
    if not ok then
        Drag.restore(changes)
        changes.guideError = true
        Log.warn("frame.drag", "Native drag guides unavailable.", err)
    end
end

-- Only edge clamping waits for the drop. Size correction runs immediately.
function Frames.settle(changes)
    local frame = changes.frame
    changes.confirmed = true
    if frame.x == changes.lastX and frame.y == changes.lastY then
        keepInside(changes, frame, frame.parent)
    end
    changes.lastX, changes.lastY = frame.x, frame.y
end

-- A picker supplies its root. The settings cog supplies only a host.
-- Return the saved changes to the caller on success. On failure undo any
-- partial resize and let the caller use the available space.
function Frames.fit(api, host, root, borderID, windowState)
    local changes = {windowState = windowState}
    local ok, err = pcall(function()
        local frame, inner
        if root then frame, inner = taskFrame(api, root)
        else frame = settingsFrame(api, host) end
        if not frame then return end

        local dw = inner and frame.width - inner.width or 0
        local dh = inner and frame.height - inner.height or 0
        if dw < 0 or dw > 48 or dh < 0 or dh > 64 then return end
        local bounds = frame.parent
        -- Use the available Hub space for settings without moving or
        -- resizing the Hub itself. Keep the live pickers' original caps.
        local width = math.max(frame.width, math.min(root and 1000 + dw or 1120, bounds.width - (root and 16 or 8)))
        local height = math.max(frame.height, math.min(root and 600 + dh or 760, bounds.height - (root and 16 or 8)))
        local oldWidth, oldHeight = host.width, host.height
        resize(changes, frame, width, height)
        if inner then resize(changes, inner, width - dw, height - dh) end
        if #changes == 0 then return end

        -- A successful setter alone doesn't mean the picker got any space.
        if (host.width <= oldWidth and host.height <= oldHeight)
            or host.width > frame.width or host.height > frame.height then
            error("client kept the original content size", 0)
        end
        keepInside(changes, frame, bounds)
        if inner then
            changes.root, changes.interfaceID, changes.rootID = root, root.interfaceID, root.staticID
            changes.clips = {}
            for _, node in ipairs({root, api.Interfaces:GetComponent(changes.interfaceID, borderID)}) do
                changes.clips[#changes.clips+1] = {node=node, id=node.staticID, w=node.width, h=node.height}
            end
            watch(api, changes, frame, inner)
        end
        if frame.x and frame.y and (frame.x < 0 or frame.y < 0
            or frame.x + frame.width > bounds.width or frame.y + frame.height > bounds.height) then
            error("larger frame would extend outside the visible area", 0)
        end
    end)
    if not ok then
        Frames.restore(changes)
        Log.warn("frame.resize", "Keeping the original window size.", err)
    elseif #changes > 0 then
        return changes
    end
end

return Frames
