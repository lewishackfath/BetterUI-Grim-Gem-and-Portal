-- The cog, sidebar and live picker edit one set of Grim Gem preferences.
-- These are local checkboxes. They never hold a reference to a game row.
local Model = require("model")
local portraits = require("portraits")
local Manager = {}

-- With the Gem closed the panels can still edit known bosses. A saved name
-- that disappears from the catalogue must remain possible to unhide.
function Manager.entries(snapshot, options, query)
    local entries = snapshot.entries
    if snapshot.portal or snapshot.status ~= "ready" then
        entries = {}
        local seen = {}
        local function add(name)
            if seen[name] then return end
            seen[name] = true
            entries[#entries+1] = {name=name, key=name}
        end
        for name, data in pairs(portraits) do
            if not data.portalOnly then add(name) end
        end
        for name in pairs(options.hidden) do add(name) end
    end
    return Model.filter(entries, query, options, true)
end

function Manager.new(api, ids, body, on, options, turn)
    local layer = api.Layer.new(body)
    layer.enabled, layer.clickthrough = true, false
    local self = {layer=layer, rows={}}

    local function check(command, caption)
        local box = api.Check.new(layer)
        box.stylesheetID = ids.StyleSheet.CHECKBOX_DEFAULT_LEFT_ALIGNED or ids.StyleSheet.CHECKBOX_DEFAULT
        box.alignment, box.buttonSize = api.CheckAlignMode.LEFT, 18
        box.label, box.enabled, box.clickthrough = caption, true, false
        local row = {box=box}
        on(box, api.Hook.ONBUTTONPRESSED, function(sender, value)
            if self.syncing or not self.open then return end
            if value == nil and (type(sender) == "boolean" or type(sender) == "number") then value = sender end
            if value == 0 or value == 1 then value = value == 1 end
            if value ~= nil and type(value) ~= "boolean" then return end
            -- A tick means visible. Only change Lua data during dispatch.
            -- Draw refreshes the widgets and Logic saves the preferences.
            options:change(command, row.entry, value)
        end)
        on(box, api.Hook.ONSCROLLWHEEL, function(_, delta)
            if delta ~= 0 and self.open then turn(delta > 0 and 1 or -1) end
        end)
        return row
    end
    local locked, article = check("hideLocked", "Hide locked"), check("dropThe", "Drop 'The'")
    local function place(node,x,y,w,h)
        node:SetPos(x,y)
        node:SetSize(w,h)
    end

    -- Both settings panels and the Gallery use this scrollable checklist.
    -- Rows stay bound to their bosses as they scroll, including offscreen.
    function self:scrollLayout(w,h,count)
        local rowHeight = 27
        local content = math.max(h,(count+1)*rowHeight)
        layer:SetScrollSize(w, content)
        local half = w//2
        place(locked.box,0,0,half,rowHeight)
        place(article.box,half,0,w-half,rowHeight)
        for i=1,count do
            self.rows[i] = self.rows[i] or check("visibility","")
            place(self.rows[i].box,0,i*rowHeight,w,rowHeight)
        end
        return content
    end

    -- Reuse checkboxes after filtering. Clear the binding on spare rows and
    -- ignore any change callbacks raised by assigning the checkbox values.
    function self:paint(shown)
        self.syncing = true
        locked.box.value, article.box.value = options.hideLocked, options.dropThe
        for i,row in ipairs(self.rows) do
            local entry = shown[i]
            row.entry, row.box.hidden = entry, not entry
            if entry then
                row.box.label = Model.displayName(entry, options)
                row.box.value = not options.hidden[entry.name]
            end
        end
        self.syncing = false
    end
    return self
end

return Manager
