-- Shared sidebar and Hub log. Native input callbacks only queue work.
-- A text export is local, editable and disconnected from the saved records.
local Log = require("diagnostics")
local Panel = {}

function Panel.new(api, ids, view, label, button, on, place)
    local layer = api.Layer.new(view.panel)
    layer.enabled, layer.clickthrough, layer.hidden = true, false, true
    local page, copying, field = 1, false, nil
    local fieldWidth
    local function caption(colour)
        local node = label(layer, "")
        node.font = ids.Font.MUSEO_SANS_13PT_REGULAR
        node.rgba = colour or 0xF1E4C9FF
        return node
    end
    local status, position = caption(0xECC76DFF), caption(0xECC76DFF)
    local level, code, detail = caption(), caption(), caption()
    local function control(text, action)
        return button(layer, text, function() view.pendingTask = action end)
    end
    local newer, older = control("Newer","newer"), control("Older","older")
    local clear, export = control("Clear log","clear"), control("Export text","export")
    local support = api.Check.new(layer)
    support.stylesheetID = ids.StyleSheet.CHECKBOX_DEFAULT_LEFT_ALIGNED or ids.StyleSheet.CHECKBOX_DEFAULT
    support.alignment, support.buttonSize = api.CheckAlignMode.LEFT, 18
    support.label, support.value = "Support logging", Log.enabled
    support.enabled, support.clickthrough = true, false
    on(support, api.Hook.ONBUTTONPRESSED, function(sender,value)
        if view.syncing then return end
        if value == nil and (type(sender) == "number" or type(sender) == "boolean") then value = sender end
        if value == 0 or value == 1 then value = value == 1 end
        if value ~= nil and type(value) ~= "boolean" then return end
        Log.setSupport(value)
        view.pendingTask = "support"
    end)
    -- Each panel owns its current entry and copy field. Refreshing one panel
    -- must leave text being selected in the other panel alone.
    local function update(x,y,w,h,action)
        place(layer,x,y,w,h)
        if action == "log" then page, copying = 1, false end
        if action == "older" then page = page+1 end
        if action == "newer" then page = page-1 end
        if action == "clear" then Log.requestClear() end
        local _, count = Log.entry(1)
        page = math.max(1, math.min(count,page))
        local entry = Log.entry(page)
        if action == "export" and entry then
            copying = not copying
            if copying then
                if not field then
                    field = api.InputField.new(layer)
                    field.stylesheetID = ids.StyleSheet.INPUT_DEFAULT
                    field:Setup(api.TextContentVisibilityMode.VISIBLE, api.InputFieldFilterMode.NONE, 2100)
                    field.text.font = ids.Font.MUSEO_SANS_13PT_REGULAR
                end
                field.content = Log.exportText()
            end
        end
        if not entry then copying = false end
        -- Avoid resetting the text selection on periodic panel refreshes.
        if field and field.hidden == copying then
            field.hidden = not copying
            if not copying then field.content = "" end
        end
        if copying and fieldWidth ~= w then
            place(field,0,47,w,26)
            fieldWidth = w
        end
        view.syncing = true
        if support.value ~= Log.enabled then support.value = Log.enabled end
        view.syncing = false
        local wide = w >= 400
        local bottom = math.min(h,230)
        local row = bottom - (wide and 26 or 52)
        local compact = row < 78
        place(support,0,0,w,23)
        place(status,0,24,w-50,19)
        place(position,w-48,24,48,19)
        status.content = Log.clearFailed and "Clear failed" or Log.status()
        position.content = entry and not copying and page .. " of " .. count or ""
        level.hidden, code.hidden = not entry or copying or compact, not entry or copying or compact
        local time = entry and entry.tick and ("   tick " .. entry.tick) or ""
        level.content = entry and entry.level .. "   v" .. entry.version .. time or ""
        level.rgba = entry and entry.level == "ERROR" and 0xF49E84FF or 0xECC76DFF
        code.content = entry and entry.code or ""
        place(level,0,43,w,17)
        place(code,0,60,w,17)
        local top = (copying or (entry and not compact)) and 77 or 43
        local room = bottom-top-(entry and (wide or copying) and 29 or entry and 54 or 0)
        detail.hidden = room < 14
        detail.content = copying and "Select all and copy the text above." or entry and entry.message or "No warnings or errors."
        place(detail,0,top,w,math.min(90,room))
        newer.enabled, older.enabled, clear.enabled = page > 1, page < count, entry ~= nil
        for i,node in ipairs({newer,older,clear,export}) do
            node.hidden = not entry or (copying and i ~= 4) or (i ~= 4 and row < 43) or bottom < 100
        end
        local step = w // (wide and 5 or 3)
        place(newer,0,row,step-2,24)
        place(older,step,row,step-2,24)
        place(clear,2*step,row,(wide and step or w-2*step)-2,24)
        export.label = copying and "Back" or "Export text"
        place(export,wide and 3*step or 0,bottom-26,wide and w-3*step or w,24)
    end
    return {layer=layer, update=update}
end

return Panel
