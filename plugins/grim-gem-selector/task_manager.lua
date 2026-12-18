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

-- Keep filters fixed and recycle the list checkboxes. The owning popup
-- supplies the scroll handler and discards late events after close.
function Manager.new(api, body, items, options, turn)
    local place = items.place
    local filters, layer = api.Layer.new(body), api.Layer.new(body)
    filters.enabled, filters.clickthrough = true, false
    layer.enabled, layer.clickthrough = true, false
    local self = {filters=filters, layer=layer, rows={}}

    local function check(parent, command, caption)
        local row = {}
        row.box = items.check(parent, caption, nil, function(value)
            -- A tick means visible. Only change Lua data during dispatch.
            -- Draw refreshes the widgets and Logic saves the preferences.
            options:change(command, row.entry, value)
        end)
        items.on(row.box, api.Hook.ONSCROLLWHEEL, function(_, delta)
            if delta ~= 0 then turn(delta > 0 and 1 or -1) end
        end)
        return row
    end
    local locked = check(filters, "hideLocked", "Hide locked")
    local article = check(filters, "dropThe", "Drop 'The'")

    -- The two preferences stay above the divider when the boss list scrolls.
    function self:filterLayout(w, stacked)
        local half = w//2
        place(locked.box,0,0,stacked and w or half,25)
        place(article.box,stacked and 0 or half,stacked and 25 or 0,stacked and w or w-half,25)
    end

    function self:scrollLayout(w,h,count)
        local rowHeight = 27
        local content = math.max(h,count*rowHeight)
        layer:SetScrollSize(w, content)
        for i=1,count do
            self.rows[i] = self.rows[i] or check(layer,"visibility","")
            place(self.rows[i].box,0,(i-1)*rowHeight,w,rowHeight)
        end
        return content
    end

    -- Reuse checkboxes after filtering. Clear the binding on spare rows and
    -- ignore any change callbacks raised by assigning the checkbox values.
    function self:paint(shown)
        items.setChecked(locked.box, options.hideLocked)
        items.setChecked(article.box, options.dropThe)
        for i,row in ipairs(self.rows) do
            local entry = shown[i]
            row.entry, row.box.hidden = entry, not entry
            if entry then
                row.box.label = Model.displayName(entry, options)
                items.setChecked(row.box, not options.hidden[entry.name])
            end
        end
    end
    return self
end

return Manager
