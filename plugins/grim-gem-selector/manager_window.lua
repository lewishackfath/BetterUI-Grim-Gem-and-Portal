-- A floating, local-only checklist shared by the sidebar and Hub cog.
-- Native input handlers queue scrolling or closing for the next logic tick.
local Manager = require("task_manager")
local Window = {}

local function overlay(api, ids)
    local key = ids.Component and ids.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP
    if key then return api.Interfaces:GetComponent(key) end
end

function Window.open(api, ids, view, tasks, on, button, label, place)
    local ok, parent = pcall(overlay,api,ids)
    -- Outside the game HUD, keep the dialog within the settings surface.
    if not ok or not parent or not parent.visibleGlobal or parent.width < 300 or parent.height < 220 then
        parent = view.panel
    end
    local floating = parent ~= view.panel
    local root = api.Layer.new(parent)
    root.enabled, root.clickthrough = true, false
    root:MoveToFront()
    local popup = {root=root}
    view.managerWindow = popup
    -- A HUD rebuild can replace a floating root without closing either
    -- settings panel. Do not destroy or repaint a recycled child.
    local category, dynamic = root.categoryID, root.dynamicID
    local function lookup() return parent:GetChild(category,dynamic) end
    local checked, child = pcall(lookup)
    local tracked = checked and child == root
    local function current()
        if floating and overlay(api,ids) ~= parent then return false end
        return not tracked or lookup() == root
    end
    function popup:close()
        if self.closed then return end
        self.closed = true
        if self.manager then self.manager.open = false end
        view.managerWindow = nil
        pcall(function() if current() then root:Destroy() end end)
    end
    local function queue(action)
        if not popup.closed then view.pendingTask = action end
    end
    local background = api.Canvas.new(root)
    background.clickthrough = true
    local title = label(root,"Manage Boss List",true)
    title.font, title.rgba = ids.Font.MUSEO_SANS_19PT_REGULAR or ids.Font.MUSEO_SANS_15PT_REGULAR, 0xF2CC7BFF
    local hint = label(root,"",true)
    hint.font, hint.rgba = ids.Font.MUSEO_SANS_13PT_REGULAR, 0xDDCEB0FF
    local function done() queue("done") end
    local close = button(root,"X",done)
    local restore = button(root,"Unhide all",function() queue("restore") end)
    local finish = button(root,"Done",done)
    local track = api.Canvas.new(root)
    track.enabled, track.clickthrough = true, false
    local offset, limit, travel, thumb = 0,0,0,0
    local function scroll(y)
        offset = math.max(0,math.min(limit,math.floor(y)))
        queue("scroll")
    end
    local function wheel(delta) scroll(offset+delta*54) end
    local function seek(_,_,y)
        if travel > 0 and type(y) == "number" then scroll((y-thumb/2)*limit/travel) end
    end
    on(track,api.Hook.ONCLICK,seek)
    on(track,api.Hook.ONHOLD,seek)
    on(track,api.Hook.ONSCROLLWHEEL,function(_,delta) wheel(delta) end)
    local manager = Manager.new(api,ids,root,on,tasks,wheel)
    popup.manager, manager.open = manager,true
    local list = manager.layer
    local width,height,count
    -- Rebuild the scroll extent only when its dimensions or row count change.
    -- The checked values can change independently in the other settings panel.
    function popup:update(snapshot,action)
        if not current() then self:close(); return end
        if action=="restore" then tasks:change("restore") end
        local host = floating and parent or view.parent
        local w,h = math.min(430,host.width-10),math.min(510,host.height-10)
        if w < 155 or h < 145 then self:close(); return end
        local entries = Manager.entries(snapshot,tasks,"")
        local resized = w~=width or h~=height or count~=#entries
        local top = w<280 and 36 or 58
        local body = h-top-49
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
            background:AddRectangle(9,top-2,w-18,body+4,0x161313FF)
            place(title,4,2,w-34,30)
            place(close,w-28,5,22,22)
            hint.hidden = w<280
            place(hint,8,32,w-16,23)
            place(list,14,top,w-46,body)
            place(track,w-27,top,15,body)
            place(restore,9,h-38,math.min(116,w//2-10),28)
            place(finish,w-math.min(108,w//2),h-38,math.min(99,w//2-9),28)
            local content = manager:scrollLayout(w-46,body,count)
            limit = content-body
            thumb = math.max(18,body*body//content)
            travel = body-thumb
        end
        offset = math.min(offset,limit)
        list:SetScrollPos(0,offset)
        track:Clear()
        track:AddRectangle(0,0,15,body,0x44372AFF)
        track:AddRectangle(2,offset*travel//math.max(1,limit),11,thumb,0xCBA768FF)
        local visible = 0
        for _, entry in ipairs(entries) do
            if not tasks.hidden[entry.name] then visible=visible+1 end
        end
        hint.content = string.format("Tick bosses to include  (%d of %d)",visible,count)
        manager:paint(entries)
    end
    return popup
end

return Window
