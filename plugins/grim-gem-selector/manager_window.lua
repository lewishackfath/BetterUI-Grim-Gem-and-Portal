-- One floating checklist for the sidebar, Hub cog and Pick a Task.
-- Its search and scroll position belong to this opening, never to the picker.
local Manager = require("task_manager")
local Window = {}
local active

local function overlay(api, ids)
    local key = ids.Component and ids.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP
    if key then return api.Interfaces:GetComponent(key) end
end

-- All three entry points share one active popup. Retire its callbacks
-- before assigning the next owner, even when both panels stay open.
function Window.open(api, ids, view, tasks, widgets)
    if active then active:close() end
    local ok, parent = pcall(overlay,api,ids)
    -- Without a usable HUD, keep the popup on its owning panel.
    if not ok or not parent or not parent.visibleGlobal or parent.width < 300 or parent.height < 220 then
        parent = view.panel
    end
    local floating = parent ~= view.panel
    local root = api.Layer.new(parent)
    root.enabled, root.clickthrough = true, false
    root:MoveToFront()
    local popup = {root=root}
    active, view.managerWindow = popup, popup
    -- A HUD rebuild can replace a floating root without closing the
    -- underlying window. Do not destroy or repaint a recycled child.
    local category, dynamic = root.categoryID, root.dynamicID
    local function lookup() return parent:GetChild(category,dynamic) end
    local checked, child = pcall(lookup)
    local tracked = checked and child == root
    local function current()
        if floating and overlay(api,ids) ~= parent then return false end
        return not tracked or lookup() == root
    end
    function popup:close(detached)
        if self.closed then return end
        self.closed = true
        active, view.managerWindow = nil, nil
        -- The Gallery released its game buttons before opening this popup.
        -- Revalidate them on the next refresh, even if no settings changed.
        view.appliedRevision = nil
        if detached and not floating then return end
        pcall(function() if current() then root:Destroy() end end)
    end
    local items = widgets(popup)
    local on, label, place = items.on, items.label, items.place

    -- Input can arrive in batches. A late wheel or text event must not
    -- cancel a pending Done, X or Unhide all press.
    local function queue(action)
        popup.pending = true
        if action then popup[action] = true end
    end
    local function button(text,action)
        return items.button(root, text, function() queue(action) end)
    end
    local background = api.Canvas.new(root)
    background.clickthrough = true
    local title = label(root,"Manage Boss List",true)
    local titleFont = ids.Font.MUSEO_SANS_19PT_REGULAR or ids.Font.MUSEO_SANS_15PT_REGULAR
    title.rgba = 0xF2CC7BFF
    local hint = label(root,"",true)
    hint.font, hint.rgba = ids.Font.MUSEO_SANS_13PT_REGULAR, 0xDDCEB0FF
    local empty = label(root,"",true)
    empty.font, empty.rgba = ids.Font.MUSEO_SANS_13PT_REGULAR, 0xDDCEB0FF
    local close = button("X","done")
    local restore = button("Unhide all","restore")
    local finish = button("Done","done")
    local track = api.Canvas.new(root)
    track.enabled, track.clickthrough = true, false
    local offset, limit, travel, thumb = 0,0,0,0
    local query = ""
    local search = api.InputField.new(root)
    search.stylesheetID = ids.StyleSheet.INPUT_DEFAULT
    search:Setup(api.TextContentVisibilityMode.VISIBLE,api.InputFieldFilterMode.NONE,80)
    search.emptyText, search.content = "Search for a Boss", ""
    search.text.font = ids.Font.MUSEO_SANS_15PT_REGULAR
    on(search,api.Hook.ONCONTENTCHANGED,function(_,_,content)
        query = content or search.content or ""
        offset = 0
        queue()
    end)
    local function scroll(y)
        offset = math.max(0,math.min(limit,math.floor(y)))
        queue()
    end
    local function wheel(delta) scroll(offset+delta*54) end
    local function seek(_,_,y)
        if travel > 0 and type(y) == "number" then scroll((y-thumb/2)*limit/travel) end
    end
    on(track,api.Hook.ONCLICK,seek)
    on(track,api.Hook.ONHOLD,seek)
    on(track,api.Hook.ONSCROLLWHEEL,function(_,delta) wheel(delta) end)
    local manager = Manager.new(api, root, items, tasks, wheel)
    local list = manager.layer
    local width,height,count
    -- Rebuild the scroll extent only when its dimensions or row count change.
    -- A pending input can change the viewport without touching preferences.
    -- Record the revision after painting so edits from other panels also redraw.
    function popup:update(snapshot)
        if not current() then self:close(); return end
        self.pending = false
        if self.restore then tasks:change("restore"); self.restore = false end
        if self.done then self:close(); return end
        local host = floating and parent or view.parent
        local w,h = math.min(430,host.width-10),math.min(565,host.height-10)
        local stacked = w < 250
        local divider = stacked and 124 or 99
        local top = divider+29
        local body = h-top-45
        if w < 155 or body < 18 then self:close(); return end
        local entries = Manager.entries(snapshot,tasks,query)
        local resized = w~=width or h~=height or count~=#entries
        if resized then
            width,height,count = w,h,#entries
            -- Keep the window centred after changes to the client size.
            root:SetPos(-w//2,-h//2,0.5,0.5)
            root:SetSize(w,h)
            place(background,0,0,w,h)
            background:Clear()
            background:AddRectangle(0,0,w,h,0xA48A56FF)
            background:AddRectangle(2,2,w-4,h-4,0x211C1CFF)
            background:AddRectangle(3,3,w-6,29,0x392E25FF)
            background:AddRectangle(10,divider,w-20,1,0x947547FF)
            background:AddRectangle(9,top-2,w-18,body+4,0x161313FF)
            title.font = stacked and ids.Font.MUSEO_SANS_13PT_REGULAR or titleFont
            empty.content = stacked and "No matches." or "No bosses match your search."
            place(title,4,2,w-34,30)
            place(close,w-28,5,22,22)
            place(search,10,38,w-20,27)
            place(manager.filters,12,69,w-24,stacked and 50 or 25)
            manager:filterLayout(w-24,stacked)
            place(hint,8,divider+2,w-16,23)
            place(list,14,top,w-46,body)
            place(track,w-27,top,15,body)
            place(empty,10,top,w-20,body)
            place(restore,9,h-38,math.min(116,w//2-10),28)
            place(finish,w-math.min(108,w//2),h-38,math.min(99,w//2-9),28)
            local content = manager:scrollLayout(w-46,body,count)
            limit = content-body
            thumb = math.max(18,body*body//content)
            travel = body-thumb
        end
        offset = math.min(offset,limit)
        list:SetScrollPos(0,offset)
        track.hidden = limit == 0
        track:Clear()
        track:AddRectangle(0,0,15,body,0x44372AFF)
        track:AddRectangle(2,offset*travel//math.max(1,limit),11,thumb,0xCBA768FF)
        local visible = 0
        for _, entry in ipairs(entries) do
            if not tasks.hidden[entry.name] then visible=visible+1 end
        end
        hint.content = w < 340 and "Tick bosses to show" or
            string.format("Tick to show, untick to hide  (%d of %d ticked)",visible,count)
        empty.hidden = count > 0
        list.hidden = count == 0
        manager:paint(entries)
        self.revision = tasks.revision
    end
    return popup
end

return Window
