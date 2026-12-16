-- Live dialogs can use the game's own 2D controls. The settings cog
-- previews cards. The sidebar manages preferences and local diagnostics.
local Model = require("model")
local Native = require("native_rows")
local Log = require("diagnostics")
local View = {}

local gold, ink, paper = 0xA48A56FF, 0x211F1DFF, 0xF1E4C9FF
local messages = {
    closed = "Open Pick a Task or Portal Attunement.",
    gemOnly = "Open Pick a Task on your Grim Gem.",
    portalOnly = "Open Portal Attunement at War's Retreat.",
    disabled = "Enable a boss grid in the plugin settings.",
    changed = "List layout changed. Reopen the window.",
    empty = "Waiting for boss names...",
    unreadable = "Cannot read the list. Reopen the window.",
    ready = "No matches. Try another name.",
}

-- All coordinates are relative to the plugin's content area, in UI units.
local function measure(width, height, insetTop, area, taskName)
    local wide = width >= 440
    local large = width >= 700 and height >= 400
    local tight = width < 210 or height < 215
    local columns = width >= 700 and 3 or (wide and 2 or 1)
    local margin = large and 20 or (wide and 12 or 7)
    local inner = width - margin * 2
    local gap = large and 5 or 3
    local searchY = insetTop + (large and 12 or (tight and 6 or 8))
    local searchH = large and 31 or (tight and 25 or 27)
    local top = searchY + searchH + (large and 7 or 5)
    local button = large and 30 or (tight and 21 or 24)
    local footer = height - button - (large and 9 or 6)
    -- Keep long assignment names clear of the pager on narrow hosts.
    local separateTask = taskName and (width < 496 or (width < 552 and #taskName > 22))
    local taskY = separateTask and footer - button - 2 or footer
    local room = taskY - gap - top
    local gridX, gridWidth = margin, inner
    if area then
        gridX = math.max(margin, area.x)
        gridWidth = math.min(width - margin, area.x + area.width) - gridX
        top = math.max(top, area.y)
        room = math.min(taskY - gap, area.y + area.height) - top
    end
    -- Fit whole cards in the measured content area. Bound the number of
    -- simultaneously rendered NPC models on very tall screens.
    local pitch = large and 54 or 39
    local rows = math.max(1, math.min(10, room // pitch))
    local gutter = large and 10 or (wide and 6 or 0)
    local cell = (gridWidth + gutter) // columns
    local cardWidth = cell - gutter
    local size = math.min(68, math.max(1, (room + gap) // rows - gap), cell // 3)
    -- Draw each portrait directly at an integer pixel size. The extra room
    -- in a large card goes to the frame and spacing around the image.
    local inset = large and 4 or 3
    local portrait = math.min(42, size - inset * 2)
    local portraitY = (size - portrait) // 2
    local labelX = inset + portrait + (large and 11 or 8)
    local labelWidth = cardWidth - labelX - (large and 12 or 8)
    return {
        large = large, tight = tight, margin = margin, inner = inner, gap = gap,
        border = 1, searchY = searchY, searchH = searchH,
        gridX = gridX, cardWidth = cardWidth, portrait = portrait, portraitX = inset, portraitY = portraitY,
        button = button, top = top, room = room, columns = columns, cell = cell,
        capacity = rows * columns, size = size, labelX = labelX, labelWidth = labelWidth,
        footer = footer, taskY = taskY,
    }
end

local function place(item, x, y, width, height)
    item:SetPos(x, y)
    item:SetSize(width, height)
end

-- The face and the inset portrait share one canvas. All edges are
-- integer-aligned, with a narrow highlight above a darker lower bevel.
local skins = {
    blocked = {rim=0x524D49FF, light=0x454241FF, face=0x252424FF, top=0x292828FF, text=0xAAA5A0FF},
    idle =    {rim=0x69583EFF, light=0x524938FF, face=0x312E2AFF, top=0x37332DFF, text=0xE7D7B7FF},
    hover =   {rim=0xD5B270FF, light=0x907145FF, face=0x453B2BFF, top=0x51432FFF, text=0xFFF1CDFF},
    focus =   {rim=0xB79454FF, light=0x675633FF, face=0x383329FF, top=0x433B2CFF, text=0xFFDE97FF},
    preview = {rim=0xF0C573FF, light=0x71532AFF, face=0x483820FF, top=0x503F26FF, text=0xFFE8AFFF},
}

local function drawCard(canvas, g, skin, hasPicture)
    local w, h = g.cardWidth, g.size
    canvas:Clear()
    canvas:AddRectangle(1, 0, w - 2, h, 0x110F0DFF)
    canvas:AddRectangle(0, 1, w, h - 2, 0x110F0DFF)
    canvas:AddRectangle(2, 1, w - 4, h - 2, skin.rim)
    canvas:AddRectangle(1, 2, w - 2, h - 4, skin.rim)
    canvas:AddRectangle(2, 2, w - 4, h - 4, 0x1C1916FF)
    canvas:AddRectangle(2, 2, w - 4, h - 5, skin.face)
    canvas:AddRectangle(2, 2, w - 4, h // 2 - 2, skin.top)
    canvas:AddRectangle(3, 2, w - 6, 1, skin.light)
    local x, y, n = g.portraitX, g.portraitY, g.portrait
    canvas:AddRectangle(x - 2, y - 2, n + 4, n + 4, skin.rim)
    canvas:AddRectangle(x - 1, y - 1, n + 2, n + 2, 0x191715FF)
    if skin == skins.blocked and n >= 20 then
        local cx, cy = x + n // 2, y + n // 2
        canvas:AddRectangle(cx-5, cy-8, 10, 8, skin.text)
        canvas:AddRectangle(cx-3, cy-6, 6, 6, skin.face)
        canvas:AddRectangle(cx-7, cy-1, 14, 9, skin.text)
        canvas:AddRectangle(cx-1, cy+2, 2, 4, skin.face)
    elseif not hasPicture then
        local cx, cy = x + n // 2, y + n // 2
        for _,sign in ipairs({1, -1}) do
            canvas:AddLine(cx - 5, cy, cx, cy + sign * 5, 1, gold)
            canvas:AddLine(cx, cy + sign * 5, cx + 5, cy, 1, gold)
        end
    end
end

local function drawArrow(canvas, size, direction, active)
    canvas:Clear()
    local mid, arm = size // 2, size // 5
    local x = mid - direction * (arm // 2)
    local colour = active and paper or 0x716853FF
    canvas:AddLine(x, mid - arm, x + direction * arm, mid, 2, colour)
    canvas:AddLine(x, mid + arm, x + direction * arm, mid, 2, colour)
end

-- Three callers share the layout code. The sidebar returns after creating
-- preferences and history. Settings gets a preview. Only a live overlay
-- receives controls.source and can attach the game's original rows.
local function build(api, ids, parent, readSource, panel, icons, controls)
    local context = controls.name or (controls.source and controls.source.viewKey) or "panel"
    local self = { parent = parent, panel = panel, query = "", shown = {}, slots = {},
        index = 1, status = "closed" }
    local hooks, fonts = api.Hook, ids.Font
    local regular = fonts.MUSEO_SANS_15PT_REGULAR
    local small = fonts.MUSEO_SANS_13PT_REGULAR or regular
    if controls.overlay then
        -- The border spans the entire dialog. Its foreground children sit
        -- above the scrolling list. Keep the title, eye and native X clear.
        place(panel, parent.x, parent.y, parent.width, parent.height)
        panel.enabled, panel.clickthrough = true, false
        panel:MoveToFront()
    else
        panel:SetSize(0, 0, 1, 1)
    end

    local function on(item, hook, fn)
        item:Subscribe(hook, "grim-gem", function(...)
            if self.failed or self.disposed or (controls.live and not controls.live()) then return end
            local ok, err = pcall(fn, ...)
            if not ok then
                self.failed = true
                Log.error(context .. ".input", "A control failed. Reopen the panel.", err)
                -- Window and panel refresh can retire failed controls once
                -- native input dispatch has finished.
                if controls.overlay or controls.sidebar or hook == hooks.ONBUTTONPRESSED then return end
                if self.release then self:release() end
                pcall(function() panel:Destroy() end)
            end
        end)
    end

    local function label(container, content, centred)
        local item = api.Text.new(container)
        item.font = regular
        item:AlignTo(centred and api.AlignMode.CENTRE or api.AlignMode.TOPLEFT, api.AlignMode.CENTRE)
        item.content = content
        item.clickthrough = true
        return item
    end

    local function interactive(item, click)
        item.enabled = true
        item.clickthrough = false
        on(item, hooks.ONCLICK, click)
        return item
    end

    -- Both plugin panels edit the same two preferences. A programmatic
    -- update must not cause another save or recreate a live picker.
    local checks = {}
    local function createChecks()
        for i, option in ipairs(controls.settings or {}) do
            local check = api.Check.new(panel)
            checks[i] = check
            check.stylesheetID = ids.StyleSheet.CHECKBOX_DEFAULT_LEFT_ALIGNED or ids.StyleSheet.CHECKBOX_DEFAULT
            check.label, check.value = option.label, option.enabled
            check.alignment, check.buttonSize = api.CheckAlignMode.LEFT, 18
            check.enabled, check.clickthrough = true, false
            on(check, hooks.ONBUTTONPRESSED, function(sender, currentValue)
                if self.syncing then return end
                if currentValue == nil and (type(sender) == "boolean" or type(sender) == "number") then
                    currentValue = sender
                end
                controls.setEnabled(option, currentValue)
            end)
        end
    end

    function self:syncSettings()
        self.syncing = true
        for i, check in ipairs(checks) do
            local option = controls.settings[i]
            local enabled = option.pending
            if enabled == nil then enabled = option.enabled end
            if check.value ~= enabled then check.value = enabled end
        end
        self.syncing = false
    end

    function self:destroy(detached, panelRetired)
        self.disposed = true
        if detached or panelRetired then
            -- A discarded overlay can leave the native rows in place.
            -- Restore only surviving row identities, never the old panel.
            if not detached and self.direct then Native.restore(self.direct) end
            self.direct = nil
            return
        end
        if self.release then self:release() end
        if self.eye then self.eye:destroy() end
        pcall(function() panel:Destroy() end)
    end

    -- The sidebar has no list, input field, preview eye or portrait slots.
    if controls.sidebar then
        local title = label(panel, Log.pluginName)
        title.rgba = 0xECC76DFF
        local divider = api.Rectangle.new(panel)
        divider.rgba, divider.clickthrough = 0x69583EFF, true
        local help = label(panel, "Untick a grid to use the standard list.")
        help.rgba, help.font = 0xC3AD81FF, small
        createChecks()
        -- The log is readable without a click. Never attach ONCLICK to its
        -- text or replay saved lines to the console, even for an empty log.
        local status, position = label(panel, ""), label(panel, "", true)
        local level, code, detail = label(panel, ""), label(panel, ""), label(panel, "")
        for _, item in ipairs({status, position, level, code, detail}) do
            item.rgba, item.font = paper, small
        end
        status.rgba, position.rgba = 0xECC76DFF, 0xC3AD81FF
        local page, buttons = 1, {}
        local lastEntry, lastStatus
        Log.requestLoad()

        -- Create native buttons only for a populated history. Their handlers
        -- change Lua state only. The next panel refresh updates the labels.
        local function addButton(text, action)
            local button = api.Button.new(panel)
            button.stylesheetID = ids.StyleSheet.BUTTON_DEFAULT
            button.label, button.clickthrough = text, false
            on(button, hooks.ONBUTTONPRESSED, action)
            buttons[#buttons+1] = button
        end

        local function layoutLog(x, y, width, room, entry, count, caption)
            local hide = width < 130 or room < 22
            local browse = entry ~= nil and width >= 174 and room >= 111
            status.hidden, position.hidden = hide, hide or not entry or width < 174
            status.content = caption
            position.content = page .. " of " .. count
            place(status, x, y, position.hidden and width or width-54, 20)
            if not position.hidden then place(position, x+width-54, y, 54, 20) end
            level.hidden = hide or not entry or room < 40
            local time = entry and entry.tick and ("   tick " .. entry.tick) or ""
            level.content = entry and (entry.level .. "   v" .. entry.version .. time) or ""
            level.rgba = entry and entry.level == "ERROR" and 0xF49E84FF or 0xECC76DFF
            code.hidden = hide or not entry or room < 58
            code.content = entry and entry.code or ""
            place(level, x, y+20, width, 18)
            place(code, x, y+38, width, 18)
            local offset = entry and 56 or 20
            local space = room - offset - (browse and 28 or 0)
            detail.hidden = hide or space < 20
            detail.content = entry and entry.message or "No warnings or errors."
            if not detail.hidden then place(detail, x, y+offset, width, math.min(space, 76)) end

            local enabled = {page > 1, page < count, true}
            local step = (width-8)//3
            for i, button in ipairs(buttons) do
                button.hidden = not browse
                button.enabled = browse and enabled[i]
                if browse then
                    place(button, x+(i-1)*step, y+room-26, i == 3 and width-2*step or step-2, 24)
                end
            end
        end

        function self:layout(resizing)
            local w, h = parent.width, parent.height
            local entry, count = Log.entry(page)
            if not entry and page ~= 1 then
                page = 1
                entry = Log.entry(page)
            end
            local caption = Log.clearFailed and "Could not clear log" or Log.status()
            local resized = w ~= self.width or h ~= self.height
            -- Defer component creation if the first record arrived mid-resize.
            if entry and #buttons == 0 and not resizing then
                addButton("Newer", function() page = math.max(1, page-1) end)
                addButton("Older", function()
                    if Log.entry(page+1) then page = page+1 end
                end)
                addButton("Clear log", Log.requestClear)
            elseif not resized and entry == lastEntry and caption == lastStatus then
                return
            end
            lastEntry, lastStatus = entry, caption
            self.width, self.height = w, h
            panel.hidden = w <= 0 or h <= 0
            if panel.hidden then return end
            local inset = w < 190 and 4 or 10
            local inner = math.max(1, w - 2*inset)
            -- Leave room for a second line in narrow panels. Keep the
            -- original space for history and its navigation buttons.
            local narrow = inner < 230
            local top = h < 94 and 0 or (narrow and 48 or 36)
            local row = math.min(31, math.max(1, (math.min(h, 98)-top)//#checks))
            if resized then
                title.hidden, divider.hidden = top == 0, top == 0
                if top > 0 then
                    title.font = narrow and small or regular
                    place(title, inset, 4, inner, top-12)
                    place(divider, inset, top-6, inner, 1)
                end
                for i, check in ipairs(checks) do
                    local option = controls.settings[i]
                    check.label = inner < 195 and option.shortLabel or option.label
                    place(check, inset, top+(i-1)*row, inner, row)
                end
            end
            local y = top + #checks*row + 5
            -- Give checkboxes priority if the player shrinks the sidebar.
            help.hidden = h-y < (entry and 192 or 92) or inner < 130
            place(help, inset, y, inner, 42)
            if not help.hidden then y = y+46 end
            layoutLog(inset, y, inner, h-y, entry, count, caption)
        end
        on(panel, hooks.ONRESIZE, function() self:layout(true) end)
        self:layout()
        return self
    end

    local body = api.Layer.new(panel)
    body:SetSize(0, 0, 1, 1)
    local background = api.Canvas.new(body)
    background.clickthrough = not controls.overlay
    if controls.overlay then
        body.enabled, body.clickthrough = true, false
        background.enabled = true
    end
    local guards = {}
    local shield
    if controls.source then
        shield = api.Layer.new(body)
        shield:SetSize(0,0,1,1)
        shield.clickthrough, shield.hidden = true, true
    end
    local search = api.InputField.new(body)
    search.stylesheetID = ids.StyleSheet.INPUT_DEFAULT
    search:Setup(api.TextContentVisibilityMode.VISIBLE, api.InputFieldFilterMode.NONE, 80)
    search.emptyText = "Search for a Boss"
    search.text.font = regular
    search.content = ""
    -- Older client builds can reject individual text styling properties.
    pcall(function() search.emptyTextRGBA = 0xC3AB76FF end)
    pcall(function() search.text.rgba = paper end)

    local message = label(body, "", true)
    local counter = label(body, "", true)
    message.rgba, counter.rgba = paper, 0xC3AD81FF
    self.body, self.search = body, search
    self.message, self.counter = message, counter

    local function action(caption, click)
        local back = api.Canvas.new(body)
        back.clickthrough = true
        local text = interactive(label(body, caption, true), click)
        local control = {text=text, available=true}
        function control:paint()
            if not self.w then return end
            local skin = self.available and (self.hovered and skins.hover or skins.focus) or skins.idle
            back:Clear()
            back:AddRectangle(0, 0, self.w, self.h, skin.rim)
            back:AddRectangle(1, 1, self.w-2, self.h-2, skin.face)
            back:AddRectangle(2, 2, self.w-4, 1, skin.light)
            text.rgba = self.available and skin.text or 0xAF9F85FF
            text.content = self.hovered and self.note or self.caption or caption
        end
        function control:layout(x, y, w, h)
            self.left, self.top, self.w, self.h = x,y,w,h
            place(back,x,y,w,h)
            place(text,x,y,w,h)
            text.font = w < 160 and small or regular
            self:paint()
        end
        function control:hide(hidden)
            text.hidden, back.hidden = hidden, hidden
            if hidden and self.hovered then self.hovered = false; self:paint() end
        end
        local function hover(over)
            control.hovered = over
            control:paint()
            if control.onHover then control.onHover(over) end
        end
        on(text, hooks.ONMOUSEOVER, function() hover(true) end)
        on(text, hooks.ONMOUSELEAVE, function() hover(false) end)
        return control
    end
    local locate, recall, directNote
    if controls.source then
        directNote = label(body, "", true)
        directNote.rgba, directNote.font = 0xECC76DFF, small
        directNote.hidden = true
    end
    if controls.locate then
        locate = action("Show in list", function()
            if self.preview then controls.locate(self) end
        end)
        locate:hide(true)
    end
    if controls.assignment and controls.recall then
        recall = action("Previous assignment", function()
            if not self.direct and self.lastTask then controls.recall(self.lastTask) end
        end)
    end

    -- The game can receive a hover without the overlay receiving one.
    -- Put the verified name on the button even before the pointer enters.
    local function paintRecall()
        if not recall then return end
        local task = self.lastTask
        if task then
            local prefix = recall.w >= 380 and "Previous assignment - " or "Previous - "
            recall.caption = prefix .. task.name
            recall.note = not self.direct and ("Show in list - " .. task.name) or nil
        else
            recall.caption, recall.note = nil, self.taskNote
        end
        recall.available = task ~= nil
        recall:paint()
    end

    local function refreshRecall(snapshot)
        if not recall then return end
        local entry, note = controls.assignment:find(snapshot)
        local previous, previousNote = self.lastTask, self.taskNote
        self.lastTask, self.taskNote = entry, note
        return previousNote ~= note or (previous and previous.key) ~= (entry and entry.key)
            or (previous and previous.name) ~= (entry and entry.name)
    end

    local function highlight(slot)
        if not slot.number then return end
        local selected = slot.number == self.index
        local skin = slot.blocked and skins.blocked or slot.hovered and skins.hover or (selected and self.preview and skins.preview)
            or (selected and skins.focus) or skins.idle
        slot.accent.hidden = slot.blocked ~= nil or not selected
        local g = self.geometry
        if slot.blocked then
            if not slot.reason then
                slot.reason = label(slot.layer, "")
                slot.reason.font, slot.reason.rgba = small, 0xBEB3A0FF
            end
            local stacked = g.size >= 35 and #slot.name.content * 8 <= g.labelWidth
            local showReason = stacked or slot.hovered
            slot.reason.content, slot.reason.hidden = slot.blocked, not showReason
            slot.name.hidden = not stacked and showReason
            place(slot.reason, g.labelX, stacked and g.size // 2 or 0, g.labelWidth,
                stacked and g.size // 2 or g.size)
            place(slot.name, g.labelX, 0, g.labelWidth, stacked and g.size // 2 or g.size)
        elseif slot.reason then
            slot.reason.hidden, slot.name.hidden = true, false
            place(slot.name, g.labelX, 0, g.labelWidth, g.size)
        end
        slot.picture.hidden = slot.blocked ~= nil
        if slot.skin == skin then return end
        slot.skin = skin
        slot.name.rgba = skin.text
        drawCard(slot.back, self.geometry, skin, slot.hasPicture)
    end

    local function selectPreview(clicked)
        -- The first search result is highlighted, never implicitly chosen.
        self.preview = clicked and self.shown[self.index] or nil
        if self.preview then
            self.rowRetries = nil
            if directNote then directNote.hidden = true end
        end
        if locate then locate:hide(not self.preview) end
    end

    -- Re-check the live list before using a position from this page.
    local function current()
        local snapshot = readSource()
        if Model.fingerprint(snapshot) == self.fingerprint then return true end
        self:update(snapshot)
        return false
    end

    local function turn(direction)
        local g = self.geometry
        if not g then return end
        local first = self.first + direction * g.capacity
        if first < 1 or first > #self.shown or not current() then return end
        self.index = first
        self:render()
    end

    self.previous = interactive(api.Canvas.new(body), function() turn(-1) end)
    self.next = interactive(api.Canvas.new(body), function() turn(1) end)

    local function newSlot()
        local slot = { layer = api.Layer.new(body) }
        slot.back = api.Canvas.new(slot.layer)
        slot.back.clickthrough = true
        -- Clip both the arena and its 3D foreground to the portrait square.
        slot.picture = api.Layer.new(slot.layer)
        slot.picture.clickthrough = true
        slot.accent = api.Rectangle.new(slot.layer)
        slot.accent.rgba, slot.accent.clickthrough = 0xF2CC7BFF, true
        slot.name = label(slot.layer, "")
        interactive(slot.layer, function()
            if self.direct or slot.blocked then return end
            if not slot.number or not current() then return end
            self.index = slot.number
            selectPreview(true)
            for _, s in ipairs(self.slots) do if s.number then highlight(s) end end
        end)
        on(slot.layer, hooks.ONMOUSEOVER, function() slot.hovered = true; highlight(slot) end)
        on(slot.layer, hooks.ONMOUSELEAVE, function() slot.hovered = false; highlight(slot) end)
        on(slot.layer, hooks.ONSCROLLWHEEL, function(_, delta)
            if delta ~= 0 then turn(delta > 0 and 1 or -1) end
        end)
        return slot
    end

    local function positionSlot(slot, i, g)
        local row, col = (i - 1) // g.columns, (i - 1) % g.columns
        local size = g.size
        slot.left, slot.top = g.gridX + col * g.cell, g.top + row * (size + g.gap)
        place(slot.layer, slot.left, slot.top, g.cardWidth, size)
        place(slot.back, 0, 0, g.cardWidth, size)
        place(slot.picture, g.portraitX, g.portraitY, g.portrait, g.portrait)
        place(slot.accent, g.cardWidth - 5, size // 4, 2, size // 2)
        place(slot.name, g.labelX, 0, g.labelWidth, size)
        slot.name.font = g.labelWidth < 155 and small or regular
        slot.skin = nil
    end

    -- Cover the search strip, gaps and unused cells. The only hole in the
    -- footer is the previous assignment button when it has a verified row.
    local function guardGaps(g, count)
        local used = 0
        local function cover(x,y,w,h)
            if w <= 0 or h <= 0 then return end
            used = used+1
            local block = guards[used] or api.Layer.new(shield)
            guards[used] = block
            block.enabled, block.clickthrough, block.hidden = true, false, false
            place(block,x,y,w,h)
        end
        local bottom = 0
        for first = 1,count,g.columns do
            local y = self.slots[first].top
            cover(0,bottom,self.width,y-bottom)
            local right = 0
            for i = first, math.min(count, first+g.columns-1) do
                local slot = self.slots[i]
                if not slot.blocked then
                    cover(right,y,slot.left-right,g.size)
                    right = slot.left+g.cardWidth
                end
            end
            cover(right,y,self.width-right,g.size)
            bottom = y+g.size
        end
        if recall and self.lastTask then
            cover(0,bottom,self.width,recall.top-bottom)
            cover(0,recall.top,recall.left,recall.h)
            local right = recall.left + recall.w
            cover(right,recall.top,self.width-right,recall.h)
            bottom = recall.top + recall.h
        end
        cover(0,bottom,self.width,self.height-bottom)
        for i=used+1,#guards do guards[i].hidden=true end
    end

    -- Close input paths before moving native controls back. Otherwise a
    -- click could reach an unrelated row while the grid is changing pages.
    function self:release()
        local state = self.direct
        if not state then return end
        self.direct = nil
        pcall(function()
            panel.clickthrough, body.clickthrough, background.clickthrough = false, false, false
            if recall then recall.text.clickthrough = false end
            for _, slot in ipairs(self.slots) do slot.layer.clickthrough = false end
            shield.hidden, directNote.hidden = true, true
        end)
        Native.restore(state)
    end

    local function blockRows()
        self:release()
        self.blocked = true
        paintRecall()
        Log.warn(context .. ".changed", "Row layout changed. Using previews until the next opening.")
    end

    local function syncShortcut()
        local link = self.direct and self.direct.shortcut
        if link then
            -- Do not leave an empty click-through area at the other location.
            if link.row.slot then link.row.slot.layer.clickthrough = not link.atButton end
            recall.text.clickthrough = link.atButton
        end
    end

    if recall then
        recall.onHover = function(over)
            if self.direct and self.direct.shortcut then
                if not self:checkRows() then return end
                if not Native.focusPrevious(self.direct, over) then blockRows(); return end
            end
            syncShortcut()
        end
    end

    -- All cards start in preview. Open holes through the overlay only
    -- after the entire list has a verified one-to-one mapping.
    local function enableRows(g, count, retries)
        self.rowRetries = nil
        if directNote and not self.direct then directNote.hidden = true end
        if not controls.source or not Native or (count == 0 and not self.lastTask)
            or self.preview or self.blocked then return end
        local state, reason, incomplete = Native.attach(api, controls.source, self, self.snapshot, recall)
        if not state then
            if self.snapshot.uncertain then
                directNote.content, directNote.hidden = "Preview only", false
            end
            if incomplete and retries > 0 then self.rowRetries = retries - 1 end
            if not self.rowRetries then
                Log.warn(context .. ".rows", "Direct selection unavailable. Using previews.", reason)
            end
            return
        end
        self.direct = state
        local actionable = false
        for _, slot in ipairs(self.slots) do
            if state.blocked[slot] then
                slot.blocked = state.blocked[slot]
                highlight(slot)
            end
            slot.layer.clickthrough = slot.number ~= nil and not slot.blocked
            if slot.layer.clickthrough then actionable = true end
        end
        guardGaps(g, count)
        shield.hidden = false
        syncShortcut()
        paintRecall()
        directNote.content = state.portal and not actionable and "No available destinations" or controls.source.directCaption
        directNote.hidden = false
        background.clickthrough, body.clickthrough, panel.clickthrough = true, true, true
    end

    function self:checkRows()
        if not self.direct then return end
        local snapshot = readSource()
        -- The X may take effect between the frame check and this read.
        -- Leave teardown to the window owner. Even blocking input here
        -- would restore positions through handles the game may have freed.
        if snapshot.status == "closed" then return end
        if self.direct.shortcut then
            local entry = controls.assignment:find(snapshot)
            local row = self.direct.shortcut.row
            if not entry or entry.key ~= row.key or entry.name ~= row.name then
                refreshRecall(snapshot)
                blockRows()
                return
            end
        end
        if Model.fingerprint(snapshot) ~= self.fingerprint or not Native.valid(self.direct) then
            blockRows()
            return
        end
        return true
    end

    -- Recycle the visible slots for this page. Release the previous mapping
    -- before changing any labels and attach new targets only after painting.
    function self:render(keepPreview)
        self:release()
        local g = self.geometry
        if not g then return end
        local count = #self.shown
        self.first = ((self.index - 1) // g.capacity) * g.capacity + 1
        local last = math.min(count, self.first + g.capacity - 1)
        message.hidden = count > 0
        message.content = count == 0 and (messages[self.status] or messages.unreadable) or ""
        counter.hidden = count == 0
        local range = self.first == last and tostring(last) or self.first .. "-" .. last
        counter.content = count == 0 and "" or range .. " of " .. count
        self.previous.hidden, self.next.hidden = count <= g.capacity, count <= g.capacity
        if count > g.capacity then
            drawArrow(self.previous, g.button, -1, self.first > 1)
            drawArrow(self.next, g.button, 1, last < count)
        end
        selectPreview(keepPreview)
        for i, slot in ipairs(self.slots) do
            local number = self.first + i - 1
            local entry = i <= g.capacity and self.shown[number]
            if slot.number ~= number or not entry then slot.hovered = false end
            slot.number = entry and number or nil
            slot.blocked = entry and entry.blocked or nil
            slot.layer.hidden = not entry
            slot.name.content = entry and entry.name or ""
            local painted = icons:paint(api, slot, entry and not slot.blocked and (entry.portrait or entry.name), g.portrait)
            if slot.hasPicture ~= painted then slot.skin = nil end
            slot.hasPicture = painted
            if entry then highlight(slot) end
        end
        enableRows(g, math.max(0, last-self.first+1), 2)
        if not self.direct then paintRecall() end
    end

    -- Settings belong to the panel, outside the preview that the eye hides.
    local notice
    createChecks()

    function self:layout()
        local w, h = parent.width, parent.height
        if controls.overlay and (self.x ~= parent.x or self.y ~= parent.y
            or panel.width ~= w or panel.height ~= h) then
            self.x, self.y = parent.x, parent.y
            place(panel, self.x, self.y, w, h)
        end
        local taskName = self.lastTask and self.lastTask.name
        if w == self.width and h == self.height and self.layoutTask == taskName then return false end
        self.layoutTask = taskName
        self.width, self.height = w, h
        -- Hosts can be zero-sized when their ready event first fires.
        if not controls.overlay then panel.hidden = w <= 0 or h <= 0 end
        if w <= 0 or h <= 0 then self.geometry = nil; return true end
        -- During a resize the host clips the content. Avoid negative child sizes.
        w, h = math.max(160, w), math.max(148, h)
        local stacked = w < 400
        local insetTop = #checks > 0 and (stacked and 52 or 26) or 0
        h = math.max(h, 148 + insetTop)
        local area = controls.source and Native and Native.bounds(api,controls.source,parent)
        local g = measure(w, h, insetTop, area, taskName)
        self.geometry = g
        local m, b, button = g.margin, g.border, g.button
        for i, check in ipairs(checks) do
            local firstWidth = g.inner * 2 // 5
            local dx = (stacked or i == 1) and 0 or firstWidth
            local width = stacked and g.inner or (i == 1 and firstWidth or g.inner - firstWidth)
            place(check, m + dx, 4 + (stacked and (i-1) * 25 or 0), width, 24)
        end
        if notice then notice:SetPos(0, insetTop + 30) end
        place(background, 0, 0, w, h)
        background:Clear()
        background:AddRectangle(0, 0, w, h, gold)
        background:AddRectangle(b, b, w - 2*b, h - 2*b, ink)
        local eyeSpace = self.eye and 29 or 0
        local searchX, searchW = m + eyeSpace, g.inner - eyeSpace
        background:AddRectangle(searchX, g.searchY, searchW, g.searchH, gold)
        local edge = 1
        background:AddRectangle(searchX + edge, g.searchY + edge, searchW - edge * 2, g.searchH - edge * 2, ink)
        place(search, searchX + edge, g.searchY + edge, searchW - edge * 2, g.searchH - edge * 2)
        search.text.font = regular
        if self.eye then self.eye:place(m, g.searchY + (g.searchH - 22) // 2) end
        place(message, m, g.top, g.inner, math.max(0, g.room))
        local compactTask = taskName and not g.large and g.taskY == g.footer
        local countWidth = g.large and 114 or (compactTask and 70 or 86)
        local right = w - m
        local left = not locate and m + (g.inner - countWidth) // 2 - button
            or right - countWidth - 2 * button
        place(self.previous, left, g.footer, button, button)
        place(counter, left + button, g.footer, countWidth, button)
        place(self.next, left + button + countWidth, g.footer, button, button)
        local actionX = m
        if recall then
            local width = math.min(taskName and 420 or 180, left - m - (compactTask and 104 or 120))
            if g.taskY ~= g.footer then
                width = math.min(g.inner, 360)
            else
                actionX = m + width + 7
            end
            recall:layout(m, g.taskY, width, button)
            if taskName and width < 380 then recall.text.font = small end
        end
        if locate then locate:layout(actionX, g.footer, compactTask and 94 or 106, button) end
        if directNote then place(directNote, actionX, g.footer, left-actionX, button) end
        counter.font = (g.tight or compactTask) and small or regular
        for i = 1, g.capacity do
            self.slots[i] = self.slots[i] or newSlot()
            positionSlot(self.slots[i], i, g)
        end
        return true
    end

    -- A search forces filtering even when the native list is unchanged.
    -- A resize or a new previous assignment only needs a fresh render.
    function self:update(snapshot, force)
        if controls.overlay and snapshot.status == "closed" then return end
        self.snapshot = snapshot
        local changedTask = refreshRecall(snapshot)
        local resized = self:layout()
        local fingerprint = Model.fingerprint(snapshot)
        local keep = self.preview ~= nil
        if force or fingerprint ~= self.fingerprint then
            self.fingerprint, self.status = fingerprint, snapshot.status
            search.emptyText = snapshot.portal and "Search for a Boss or Destination" or "Search for a Boss"
            self.index, self.shown = 1, {}
            keep = false
            if snapshot.status == "ready" then
                self.shown = Model.filter(snapshot.entries, self.query)
            end
        elseif not resized and not changedTask then
            -- The caption fingerprint cannot tell us when a late control
            -- arrives. Check on at most two more normal logic refreshes.
            if self.rowRetries and self.geometry and not self.direct then
                enableRows(self.geometry, math.min(self.geometry.capacity, #self.shown-self.first+1),
                    self.rowRetries)
            end
            return
        end
        self:render(keep)
    end

    -- Hide only the preview in standard mode. Keep the eye and options.
    if controls.eye then
        self.eye = controls.eye(panel)
        notice = label(panel, "Standard view is active.", true)
        notice.rgba, notice.hidden = paper, true
        notice:SetPos(0, 30)
        notice:SetSize(0, 53, 1, 0)
        function self:syncEye(available, standard)
            self.eye.layer.hidden = not available
            if not available then self.eye:hideHint() end
            self.eye:setStandard(standard)
            body.hidden, notice.hidden = standard, not standard
        end
    end

    on(search, hooks.ONCONTENTCHANGED, function(_, _, content)
        self.query = content or search.content or ""
        self:update(readSource(), true)
    end)
    -- Overlay dimensions follow the separate list host in update(). Its
    -- own SetSize must not recursively start another layout while moving.
    if not controls.overlay then
        on(panel, hooks.ONRESIZE, function()
            if self:layout() then self:render(self.preview ~= nil) end
        end)
    end
    return self
end

function View.new(api, ids, parent, readSource, icons, controls)
    controls = controls or {}
    local panel = api.Layer.new(controls.overlay or parent)
    local ok, result = pcall(build, api, ids, parent, readSource, panel, icons, controls)
    if ok then return result end
    pcall(function() panel:Destroy() end)
    error(result)
end

return View
