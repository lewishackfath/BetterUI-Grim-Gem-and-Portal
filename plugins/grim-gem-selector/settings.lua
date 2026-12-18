-- Settings and diagnostics for both plugin panels. Boss search lives
-- in the separate Manage Boss List window, not in the settings tabs.
local Log = require("diagnostics")
local LogPanel = require("log_panel")
local Settings = {}

local function place(item, x, y, w, h)
    item:SetPos(x, y)
    item:SetSize(math.max(1,w), math.max(1,h))
end

-- Each host owns its controls and active tab. Read shared preferences
-- on refresh so edits in the other panel appear without rebuilding either.
function Settings.build(api, ids, view, controls, items)
    local label, button = items.label, items.button
    local panel, host = view.panel, view.parent
    local tasks, portal = controls.taskOptions, controls.portalOptions
    local small = ids.Font.MUSEO_SANS_13PT_REGULAR
    local titleFont = ids.Font.MUSEO_SANS_19PT_REGULAR or ids.Font.MUSEO_SANS_15PT_REGULAR

    -- Both plugin panels edit the same two preferences. A programmatic
    -- update must not cause another save or recreate a live picker.
    local switches = {}
    local function checkLabel(option, narrow)
        if not controls.sidebar then
            return option == controls.settings[1] and "Enable Grim Gem UI Tweaks" or "Enable War's Portal UI Tweaks"
        end
        return (narrow and option.shortLabel) or option.label
    end
    for i, option in ipairs(controls.settings) do
        switches[i] = items.check(panel, checkLabel(option, false), option.enabled, function(value)
            controls.setEnabled(option, value)
        end)
    end

    function view:syncSettings()
        for i, check in ipairs(switches) do
            local option = controls.settings[i]
            local enabled = option.pending
            if enabled == nil then enabled = option.enabled end
            local text = checkLabel(option, self.narrowChecks)
            if check.label ~= text then check.label = text end
            items.setChecked(check, enabled)
        end
    end

    -- Keep the binding with each filter so layout and refresh use the
    -- same order, even where the two pickers share a preference name.
    local function addFilter(section, caption, options, field)
        local box = items.check(section.layer, caption, options[field], function(value)
            if options == tasks then tasks:change(field, nil, value) else portal:change(field, value) end
        end)
        table.insert(section.filters, {box=box, options=options, field=field})
    end

    local function section(name)
        local layer = api.Layer.new(panel)
        layer.enabled, layer.clickthrough = true, false
        local canvas = api.Canvas.new(layer)
        canvas.clickthrough = true
        local title = label(layer, name)
        title.rgba, title.font = 0xF2CC7BFF, titleFont
        return {layer=layer, background=canvas, title=title, filters={}}
    end

    -- Both panels share the same state and callbacks. The narrow sidebar
    -- gives each picker a tab. The wider cog shows both sections at once.
    local sidebar = controls.sidebar
    local tab = sidebar and "gem" or "settings"
    local tabs, title, divider, logPanel = {}
    if sidebar then
        title = label(panel, Log.pluginName)
        title.rgba = 0xECC76DFF
        divider = api.Rectangle.new(panel)
        divider.rgba, divider.clickthrough = 0x69583EFF, true
    end
    local function addTab(name, caption)
        local node = button(panel, caption, function() view.pendingTask = name end)
        tabs[#tabs+1] = {node=node, name=name}
    end
    if sidebar then
        addTab("gem","Grim Gem")
        addTab("portal","Portal")
    else
        addTab("settings","Settings")
    end
    addTab("log",sidebar and "Log" or "Local log")
    Log.requestLoad()
    local gem = section("Grim Gem")
    local war = section("War's Portal Attunement")
    local sections = {gem, war}
    addFilter(gem, "Hide Locked Bosses", tasks, "hideLocked")
    addFilter(gem, 'Drop "The"', tasks, "dropThe")
    addFilter(war, sidebar and "Hide already attuned" or "Hide Already Attuned Locations", portal, "hideAttuned")
    addFilter(war, sidebar and "Hide locked" or "Hide Locked Locations", portal, "hideLocked")
    local status = label(war.layer, sidebar and "Better Teleport UIs 1.1.0+? Untick War's Portal."
        or "Using Better Teleport UIs 1.1.0 or later? Untick Enable War's Portal UI Tweaks.")
    status.font, status.rgba = small, 0xD7C49FFF
    local manage = button(gem.layer, "Manage Boss List", function() view.pendingTask = "manage" end)

    local function drawSection(section, switch, x, y, w, h)
        local pad = sidebar and 3 or w >= 310 and 14 or 7
        -- Reserve the enable switch and footer plus a heading in the cog.
        -- The portal compatibility note needs a second line on narrow panels.
        local rows = #section.filters + (sidebar and 2 or 3) + (section == war and 1 or 0)
        local step = math.max(1,math.min(sidebar and 32 or 50, (h-8)//rows))
        local header = sidebar and 0 or math.min(46, step+1)
        local inner = w-2*pad
        place(section.layer,x,y,w,h)
        local back = section.background
        place(back,0,0,w,h)
        back:Clear()
        back:AddRectangle(0,0,w,h,0x685336FF)
        back:AddRectangle(1,1,w-2,h-2,0x211C1CFF)
        section.title.hidden = sidebar
        if not sidebar then
            back:AddRectangle(1,1,w-2,header-1,0x342C26FF)
            back:AddRectangle(1,header,w-2,1,0x947547FF)
        end
        section.title.font = step < 28 and ids.Font.MUSEO_SANS_15PT_REGULAR or titleFont
        place(section.title,pad,0,inner,header)
        -- The shared enable switches are direct children of the panel.
        switch:MoveToFront()
        place(switch,x+pad,y+header+2,inner,step)
        for i, filter in ipairs(section.filters) do
            place(filter.box,pad,header+i*step+2,inner,step)
        end
        local footer = header+(#section.filters+1)*step+3
        if section == gem then
            place(manage,pad,footer,math.min(190,inner),math.min(32,step-1))
        else
            place(status,pad,footer,inner,math.max(1,h-footer-2))
        end
    end

    -- Apply queued panel actions during refresh. Only resize or raise controls
    -- when the host dimensions or the selected tab change.
    function view:update(snapshot)
        local action = self.pendingTask
        self.pendingTask = nil
        if action == "gem" or action == "portal" or action == "log" or action == "settings" then
            self:closeManager()
            tab = action
        elseif action == "manage" then
            self:openManager(snapshot)
        elseif self.managerWindow then
            self.managerWindow:update(snapshot)
        end
        local w, h = host.width, host.height
        panel.hidden = w <= 0 or h <= 0
        if panel.hidden then return end
        local resizing = self.width ~= w or self.height ~= h or self.layoutMode ~= tab
        self.width, self.height, self.layoutMode = w,h,tab
        local pad = sidebar and 3 or w >= 600 and 14 or 5
        local top = pad
        self.narrowChecks = sidebar and w < 206
        if sidebar and h >= 200 then
            top = w < 250 and 44 or 32
        end
        if resizing then
            if title then
                title.hidden, divider.hidden = top == pad, top == pad
                title.font = w < 250 and small or ids.Font.MUSEO_SANS_15PT_REGULAR
                place(title, pad, 1, w-2*pad, top-5)
                place(divider, pad, top-3, w-2*pad, 1)
            end
            local width = math.min(134,(w-2*pad)//#tabs)
            for i,item in ipairs(tabs) do
                item.node.enabled = tab ~= item.name
                local x = pad+(i-1)*width
                if sidebar and i > 1 then x = x+10 end
                place(item.node,x,top,width-2+(sidebar and (i==1 and 10 or i==3 and -10 or 0) or 0),24)
            end
            local noGem, noWar = tab~="gem" and tab~="settings", tab~="portal" and tab~="settings"
            gem.layer.hidden, switches[1].hidden = noGem, noGem
            war.layer.hidden, switches[2].hidden = noWar, noWar
            if tab=="log" and not logPanel then logPanel=LogPanel.new(api,ids,self,items,place) end
            if logPanel then logPanel.layer.hidden = tab~="log" end
        end
        top = top+28
        if tab=="log" then
            logPanel.update(pad,top,w-2*pad,math.max(1,h-top-pad),action)
            return
        end
        w, h = math.max(146,w), math.max(145,h)
        if resizing then
            if sidebar then
                self:syncSettings()
                drawSection(tab=="gem" and gem or war, switches[tab=="gem" and 1 or 2],
                    pad,top,w-2*pad,h-top-pad)
            else
                local stacked = w < 550 or h-top >= 448
                local width = stacked and w-2*pad or (w-3*pad)//2
                local height = stacked and (h-top-2*pad)//2 or h-top-pad
                drawSection(gem,switches[1],pad,top,width,height)
                drawSection(war,switches[2],stacked and pad or width+2*pad,
                    stacked and top+height+pad or top,width,height)
            end
            -- drawSection raises switches. A local popup must cover them
            -- when no HUD is available to host a separate floating window.
            if self.managerWindow then self.managerWindow.root:MoveToFront() end
        end
        for _, section in ipairs(sections) do
            for _, filter in ipairs(section.filters) do
                items.setChecked(filter.box, filter.options[filter.field])
            end
        end
    end
    items.on(panel,api.Hook.ONRESIZE,function() view.pendingTask = view.pendingTask or "layout" end)
    return view
end

return Settings
