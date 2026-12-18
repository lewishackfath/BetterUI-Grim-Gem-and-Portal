-- The sidebar and Hub cog share the panel lifecycle with the two pickers.
-- Only an open picker builds a Gallery and attaches native row controls.
local Settings = require("settings")
local Model = require("model")
local Sort = require("sort_order")
local ManagerWindow = require("manager_window")
local Native = require("native_rows")
local Log = require("diagnostics")
local View = {}

local gold, ink, paper = 0xA48A56FF, 0x211F1DFF, 0xF1E4C9FF
local messages = {
    changed = "List layout changed. Reopen the window.",
    empty = "Waiting for boss names...",
    unreadable = "Cannot read the list. Reopen the window.",
    ready = "No matches. Try another name.",
}

-- All coordinates are relative to the plugin's content area, in UI units.
local function measure(width, height, area)
    local wide = width >= 440
    local large = width >= 700 and height >= 400
    local tight = width < 210 or height < 215
    local margin = large and 20 or (wide and 12 or 7)
    local inner = width - margin * 2
    local gap = large and 10 or 6
    local searchY = large and 12 or (tight and 6 or 8)
    local searchH = large and 31 or (tight and 25 or 27)
    local top = searchY + searchH + (large and 7 or 5)
    local button = large and 30 or (tight and 21 or 24)
    local footer = height - button - (large and 9 or 6)
    local room = footer - gap - top
    local gridX, gridWidth = margin, inner
    if area then
        gridX = math.max(margin, area.x)
        gridWidth = math.min(width - margin, area.x + area.width) - gridX
        top = math.max(top, area.y)
        room = math.min(footer - gap, area.y + area.height) - top
    end

    -- Reserve a fixed strip so the grid does not jump sideways while filtering.
    gridWidth = gridWidth - 19
    -- Gallery tiles keep the same minimum size on smaller displays.
    -- Reduce the column count before shrinking any portraits.
    local columns = math.max(1, math.min(7, (gridWidth + gap) // 129))
    local rows = math.max(1, math.min(3, (room + gap) // 120))
    local cell = (gridWidth + gap) // columns
    local cardWidth = cell - gap
    local size = math.max(1, math.min(cardWidth + 27, (room + gap) // rows - gap))
    local portrait = math.max(1, math.min(cardWidth, size) - 4)
    gridX = gridX + (gridWidth - columns * cell + gap) // 2
    local used = rows * (size + gap) - gap
    top = top + math.max(0, (room - used) // 2)
    return {
        labelH = math.min(size, large and 48 or 43),
        large = large, margin = margin, inner = inner, gap = gap,
        border = 1, searchY = searchY, searchH = searchH,
        gridX = gridX, cardWidth = cardWidth, portrait = portrait,
        button = button, top = top, room = used, columns = columns, cell = cell,
        capacity = rows * columns, size = size, labelX = 3, labelWidth = cardWidth - 6,
        footer = footer,
    }
end

local function place(item, x, y, width, height)
    item:SetPos(x, y)
    item:SetSize(width, height)
end

-- Buttons and cards share a palette. The blocked style also colours the padlock.
local skins = {
    blocked = {rim=0x524D49FF, light=0x454241FF, face=0x252424FF, text=0xAAA5A0FF},
    idle =    {rim=0x69583EFF, light=0x524938FF, face=0x312E2AFF, text=0xE7D7B7FF},
    hover =   {rim=0xD5B270FF, light=0x907145FF, face=0x453B2BFF, text=0xFFF1CDFF},
    focus =   {rim=0xB79454FF, light=0x675633FF, face=0x383329FF, text=0xFFDE97FF},
    preview = {rim=0xF0C573FF, light=0x71532AFF, face=0x483820FF, text=0xFFE8AFFF},
}

-- Fallback for a missing locked portrait or a rejected lighting call.
local function drawLocked(canvas, w, h)
    local x, y = w // 2, (h - 23) // 2
    local dark, edge, brass = 0x0E0C0BFF, 0x67573EFF, 0xBAA077FF
    canvas:AddRectangle(x-8, y-14, 16, 3, edge)
    canvas:AddRectangle(x-10, y-12, 5, 12, edge)
    canvas:AddRectangle(x+5, y-12, 5, 12, edge)
    canvas:AddRectangle(x-7, y-13, 14, 2, dark)
    canvas:AddRectangle(x-9, y-11, 3, 10, dark)
    canvas:AddRectangle(x+6, y-11, 3, 10, dark)
    canvas:AddRectangle(x-14, y-3, 28, 18, edge)
    canvas:AddRectangle(x-13, y-2, 26, 16, dark)
    canvas:AddRectangle(x-3, y+2, 6, 5, brass)
    canvas:AddRectangle(x-1, y+7, 2, 4, brass)
end

local function drawCard(canvas, g, skin, hasPicture, masked)
    local w, h = g.cardWidth, g.size
    canvas:Clear()
    canvas:AddRectangle(1, 0, w - 2, h, 0x110F0DFF)
    canvas:AddRectangle(0, 1, w, h - 2, 0x110F0DFF)
    canvas:AddRectangle(2, 1, w - 4, h - 2, skin.rim)
    canvas:AddRectangle(1, 2, w - 2, h - 4, skin.rim)
    canvas:AddRectangle(2, 2, w-4, h-4, skin == skins.blocked and 0x302A26FF or 0x100E0CFF)
    local n = g.portrait
    local cx = (w - n) // 2 + n // 2
    if masked and not hasPicture and w >= 36 and h >= 62 then
        drawLocked(canvas, w, h)
    elseif skin == skins.blocked and not hasPicture and n >= 20 then
        local cy = math.max(11, (h-g.labelH)//2)
        canvas:AddRectangle(cx-5, cy-8, 10, 8, skin.text)
        canvas:AddRectangle(cx-3, cy-6, 6, 6, skin.face)
        canvas:AddRectangle(cx-7, cy-1, 14, 9, skin.text)
        canvas:AddRectangle(cx-1, cy+2, 2, 4, skin.face)
    elseif not hasPicture then
        local cy = 2 + n // 2
        for _,sign in ipairs({1, -1}) do
            canvas:AddLine(cx - 5, cy, cx, cy + sign * 5, 1, gold)
            canvas:AddLine(cx, cy + sign * 5, cx + 5, cy, 1, gold)
        end
    end
end

-- Reserve the actual line count over the NPC where font metrics exist.
local function captionHeight(slot, g)
    local text = slot.name.content
    if config and config.Font then
        local ok, lines = pcall(function()
            return config.Font.FromID(slot.name.font):GetStringLineCount(text, g.labelWidth)
        end)
        if ok and lines == 1 then return 19 end
        if ok and lines == 2 then return math.min(36, g.labelH) end
        if ok and type(lines) == "number" and lines > 2 then return g.labelH end
    end
    return #text * 9 <= g.labelWidth and 19 or g.labelH
end

-- The fade sits above the arena and model but below the caption. Its
-- hit area is transparent so the original row owns the whole card.
local function shadeTile(slot, g, captionHeight)
    local shade, w, h = slot.shade, g.cardWidth, g.size
    place(shade, 0, 0, w, h)
    shade:Clear()
    -- A dark backing stays behind the full caption even when a bright
    -- arena or a moving model passes under a multi-line name.
    local depth = math.min(h-4, captionHeight + 4)
    local top = h-2-depth
    shade:AddRectangle(2, top, w-4, depth, 0x090706D8)
    if shade.AddGradientV and shade.AddGradientH then
        local fade = math.min(16,top-2)
        if fade > 0 then shade:AddGradientV(2, top-fade, w-4, fade, 0x09070600, 0x090706D8) end
        shade:AddGradientV(2, 2, w-4, 7, 0x0E0B0990, 0x0E0B0900)
        shade:AddGradientH(2, 2, 8, h-4, 0x0E0B09AF, 0x0E0B0900)
        shade:AddGradientH(w-10, 2, 8, h-4, 0x0E0B0900, 0x0E0B09AF)
    end
end

local function build(api, ids, parent, readSource, panel, icons, controls)
    local context = controls.name or controls.source.viewKey
    local self = {parent = parent, panel = panel}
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

    local function on(item, hook, fn, popup)
        item:Subscribe(hook, "grim-gem", function(...)
            -- Ignore callbacks from a closed popup and clicks on the Gallery
            -- underneath an open popup. Settings tabs can still dismiss it.
            if (popup or controls.overlay) and self.managerWindow ~= popup then return end
            if self.failed or self.disposed or (controls.live and not controls.live()) then return end
            local ok, err = pcall(fn, ...)
            if not ok then
                -- The owner retires failed controls after native input dispatch.
                self.failed = true
                Log.error(context .. ".input", "A control failed. Reopen the panel.", err)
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

    -- Bind every control to the panel or popup that created it. The same
    -- subscription guard covers recycled rows, late events and closed windows.
    local function widgets(popup)
        local items = {label=label, place=place}
        local syncing = false
        function items.on(item, hook, handler)
            on(item, hook, handler, popup)
        end

        function items.button(parent, caption, action)
            local node = api.Button.new(parent)
            node.stylesheetID = ids.StyleSheet.BUTTON_DEFAULT
            node.label, node.enabled, node.clickthrough = caption, true, false
            items.on(node, hooks.ONBUTTONPRESSED, action)
            return node
        end

        -- The client can report (sender, current, previous), the value
        -- alone, or just a sender. Preserve nil for a toggle and convert
        -- integer zero explicitly because it is truthy in Lua.
        function items.check(parent, caption, initial, change)
            local box = api.Check.new(parent)
            box.stylesheetID = ids.StyleSheet.CHECKBOX_DEFAULT_LEFT_ALIGNED or ids.StyleSheet.CHECKBOX_DEFAULT
            box.alignment, box.buttonSize = api.CheckAlignMode.LEFT, 18
            box.label, box.enabled, box.clickthrough = caption, true, false
            if initial ~= nil then box.value = initial end
            items.on(box, hooks.ONBUTTONPRESSED, function(sender, value)
                if syncing then return end
                if value == nil and (type(sender) == "boolean" or type(sender) == "number") then value = sender end
                if value == 0 or value == 1 then value = value == 1 end
                if value == nil or type(value) == "boolean" then change(value) end
            end)
            return box
        end

        -- A programmatic change can fire the same hook as a user press.
        function items.setChecked(box, value)
            if box.value == value then return end
            syncing = true
            box.value = value
            syncing = false
        end
        return items
    end

    function self:openManager(snapshot)
        local popup = ManagerWindow.open(api, ids, self, controls.taskOptions, widgets)
        popup:update(snapshot)
    end

    function self:closeManager(detached)
        if self.managerWindow then self.managerWindow:close(detached) end
    end

    function self:destroy(detached, panelRetired)
        self.disposed = true
        self:closeManager(detached or panelRetired)
        if detached or panelRetired then
            -- A discarded overlay can leave the native rows in place.
            -- Restore only surviving row identities, never the old panel.
            if not detached and self.direct then Native.restore(self.direct) end
            self.direct = nil
            return
        end
        if self.release then self:release() end
        pcall(function() panel:Destroy() end)
    end

    if controls.settings then
        return Settings.build(api, ids, self, controls, widgets())
    end

    -- A Gallery always belongs to a live picker. Start with input blocked
    -- until the full native row map has been checked and placed.
    local options = controls.taskOptions
    local preferences = options or controls.portalOptions
    self.query, self.shown, self.slots, self.locks = "", {}, {}, {}
    self.index, self.status = 1, "closed"
    local body = api.Layer.new(panel)
    body:SetSize(0, 0, 1, 1)
    body.enabled, body.clickthrough = true, false
    local background = api.Canvas.new(body)
    background.enabled, background.clickthrough = true, false
    local guards = {}
    local shield = api.Layer.new(body)
    shield:SetSize(0, 0, 1, 1)
    shield.clickthrough, shield.hidden = true, true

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
    message.rgba = paper
    self.search, self.message = search, message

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
    local directNote = label(body, "", true)
    directNote.rgba, directNote.font = 0xECC76DFF, small
    directNote.hidden = true
    local locate = action("Show in list", function()
        if self.preview then controls.locate(self) end
    end)
    locate:hide(true)
    local recall
    if controls.assignment and controls.recall then
        recall = action("Previous assignment", function()
            if not self.direct and self.lastTask then controls.recall(self.lastTask) end
        end)
    end

    -- Task buttons enqueue only local intent. The window consumes it
    -- after native input dispatch, while the same overlay still owns the list.
    local random, manage
    local function queue(command)
        self.pendingTask = {command=command, fingerprint=self.fingerprint}
    end
    local sort, syncOrder, pollOrder = Sort.dropdown(api, ids, body, preferences, function(choice)
        if not self.disposed and not self.managerWindow then queue(choice) end
    end)
    if options then
        random = action("Random Assignment", function()
            if random.available then queue("random") end
        end)
        manage = action("Manage", function() queue("manage") end)
    end

    local function toolbar(g, right)
        if manage then
            local width = g.inner >= 520 and 94 or 68
            manage:layout(right-width, g.searchY, width, g.searchH)
            right = right - width - 5
        end
        syncOrder()
        local width = math.min(224, right - g.margin - 105)
        place(sort, right-width, g.searchY, width, g.searchH)
        return right - width - 5
    end

    -- The game can receive a hover without the overlay receiving one.
    -- Put the verified name on the button even before the pointer enters.
    local function paintRecall()
        if not recall then return end
        local task = self.lastTask
        if task then
            local prefix = recall.w >= 380 and "Previous assignment - " or "Previous - "
            local name = Model.displayName(task, options)
            recall.caption = prefix .. name
            recall.note = not self.direct and ("Show in list - " .. name) or nil
        else
            recall.caption, recall.note = nil, self.taskNote
        end
        recall.available = task ~= nil
        recall:paint()
    end

    -- History supplies the name. The open list and its lock map decide whether
    -- the shortcut can be used. A hidden or locked task stays unavailable.
    local function refreshRecall(snapshot)
        if not recall then return end
        local entry, note = controls.assignment:find(snapshot)
        if entry and (entry.blocked or self.locks[entry.key]) then entry, note = nil, "Task locked" end
        if entry and options and options.hidden[entry.name] then entry, note = nil, "Task hidden" end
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
        local h = slot.captionHeight
        local showReason = slot.blocked and not slot.masked
        local depth = h + (showReason and 18 or 0)
        if slot.depth ~= depth then
            shadeTile(slot, g, depth)
            slot.depth = depth
        end
        if showReason then
            if not slot.reason then
                slot.reason = label(slot.layer, "", true)
                slot.reason.font, slot.reason.rgba = small, 0xC6B9A3FF
            end
            slot.reason.content, slot.reason.hidden = slot.blocked, false
            place(slot.reason, g.labelX, g.size - 20, g.labelWidth, 17)
        elseif slot.reason then
            slot.reason.hidden = true
        end
        local bottom = showReason and 19 or 3
        place(slot.name, g.labelX, g.size - h - bottom, g.labelWidth, h)
        slot.picture.hidden = not slot.hasPicture
        if slot.skin == skin then return end
        slot.skin = skin
        slot.name.rgba = skin == skins.idle and 0xF3D493FF or skin.text
        drawCard(slot.back, self.geometry, skin, slot.hasPicture, slot.masked)
    end

    local function selectPreview(clicked)
        -- The first search result is highlighted, never implicitly chosen.
        self.preview = clicked and self.shown[self.index] or nil
        if self.preview then
            self.rowRetries = nil
            directNote.hidden = true
        end
        locate:hide(not self.preview)
        if random then random:hide(self.preview ~= nil and not self.geometry.large) end
    end

    -- Re-check the live list before using a recycled card or queued input.
    local function current()
        local snapshot = readSource()
        if Model.fingerprint(snapshot) == self.fingerprint then return true end
        self:update(snapshot)
        return false
    end

    -- The wheel advances by one row of cards.
    -- The scroll thumb can stop partway through a row.
    -- Only queue offsets here. Native targets move together on Draw.
    local function scroll(y)
        if self.scrollLimit and self.scrollLimit > 0 then
            self.pendingOffset = math.max(0, math.min(self.scrollLimit, math.floor(y)))
        end
    end

    local function turn(direction)
        if not self.geometry then return end
        local step = self.geometry.size + self.geometry.gap
        scroll((self.pendingOffset or self.offset or 0) + direction * step)
    end

    local function wheel(_, delta)
        if delta ~= 0 then turn(delta > 0 and 1 or -1) end
    end
    local track = api.Canvas.new(body)
    track.enabled, track.clickthrough = true, false
    local function seek(_,_,y)
        if self.travel and self.travel > 0 and type(y) == "number" then
            scroll((y-self.thumb/2)*self.scrollLimit/self.travel)
        end
    end
    on(track,hooks.ONCLICK,seek)
    on(track,hooks.ONHOLD,seek)
    on(track,hooks.ONSCROLLWHEEL,wheel)
    on(background,hooks.ONSCROLLWHEEL,function(sender,delta)
        if not self.direct then wheel(sender,delta) end
    end)

    -- Clamp the offset after a filter or resize. The thumb represents the
    -- visible fraction of the content and spans the available travel.
    local function scrollbar(g, height, total)
        self.scrollLimit = math.max(0,total-height)
        self.offset = math.min(self.offset or 0,self.scrollLimit)
        track.hidden = self.scrollLimit == 0
        if track.hidden then return end
        local width = 14
        place(track,self.width-g.margin-width,g.top,width,height)
        self.thumb = math.min(height,math.max(20,height*height//total))
        self.travel = height - self.thumb
        local y = self.offset*self.travel//self.scrollLimit
        track:Clear()
        track:AddRectangle(0,0,width,height,0x120F0CFF)
        track:AddRectangle(5,0,4,height,0x483B2CFF)
        track:AddRectangle(2,y,10,self.thumb,0x8B7046FF)
        track:AddRectangle(4,y+1,6,self.thumb-2,0xDFC287FF)
    end

    local function newSlot()
        local slot = { layer = api.Layer.new(body) }
        slot.back = api.Canvas.new(slot.layer)
        slot.back.clickthrough = true
        -- Clip the arena and its 3D foreground inside the bevel.
        slot.picture = api.Layer.new(slot.layer)
        slot.picture.clickthrough = true
        slot.shade = api.Canvas.new(slot.layer)
        slot.shade.clickthrough = true
        slot.accent = api.Rectangle.new(slot.layer)
        slot.accent.rgba, slot.accent.clickthrough = 0xF2CC7BFF, true
        slot.name = label(slot.layer, "", true)
        slot.name:AlignTo(api.AlignMode.CENTRE, api.AlignMode.BOTTOMRIGHT or api.AlignMode.CENTRE)
        -- Older beta builds may reject optional text styling.
        pcall(function()
            slot.name.isShadowed, slot.name.shadowRGBA = true, 0x000000FF
            slot.name.maxLines = 3
        end)
        interactive(slot.layer, function()
            if self.direct or slot.blocked then return end
            if not slot.number or not current() then return end
            self.index = slot.number
            selectPreview(true)
            for _, s in ipairs(self.slots) do if s.number then highlight(s) end end
        end)
        on(slot.layer, hooks.ONMOUSEOVER, function() slot.hovered = true; highlight(slot) end)
        on(slot.layer, hooks.ONMOUSELEAVE, function() slot.hovered = false; highlight(slot) end)
        on(slot.layer, hooks.ONSCROLLWHEEL, wheel)
        return slot
    end

    local function positionSlot(slot, i, g)
        local row, col = (i - 1) // g.columns, (i - 1) % g.columns
        local size, pitch = g.size, g.size + g.gap
        slot.left = g.gridX + col * g.cell
        -- The card and its native control must have exactly the same
        -- visible rectangle, including the first and last partial rows.
        local top = g.top + row * pitch - (self.offset or 0) % pitch
        slot.top = math.max(g.top, top)
        slot.height = math.max(0, math.min(top + size, g.top + g.room) - slot.top)
        if slot.height == 0 then return end
        place(slot.layer, slot.left, slot.top, g.cardWidth, slot.height)
        slot.layer:SetScrollSize(g.cardWidth, size)
        slot.layer:SetScrollPos(0, slot.top - top)
        place(slot.back, 0, 0, g.cardWidth, size)
        slot.artWidth, slot.artHeight = g.cardWidth - 4, size - 4
        place(slot.picture, 2, 2, slot.artWidth, slot.artHeight)
        slot.depth = nil
        place(slot.accent, 3, size - 3, g.cardWidth - 6, 2)
        place(slot.name, g.labelX, 0, g.labelWidth, size)
        slot.name.font = g.labelWidth < 100 and small or regular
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
            if not guards[used] then on(block,hooks.ONSCROLLWHEEL,wheel) end
            guards[used] = block
            block.enabled, block.clickthrough, block.hidden = true, false, false
            place(block,x,y,w,h)
        end
        local bottom = 0
        for first = 1,count,g.columns do
            local y,h = self.slots[first].top,self.slots[first].height
            cover(0,bottom,self.width,y-bottom)
            local right = 0
            for i = first, math.min(count, first+g.columns-1) do
                local slot = self.slots[i]
                if slot.number and not slot.blocked then
                    cover(right,y,slot.left-right,h)
                    right = slot.left+g.cardWidth
                end
            end
            cover(right,y,self.width-right,h)
            bottom = y+h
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
    -- click could reach an unrelated row while the grid scrolls or filters.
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

    -- Once a live mapping becomes invalid, keep this opening in preview mode.
    -- A later redraw must never re-enable stale click targets.
    local function blockRows()
        self:release()
        self.blocked = true
        if random then
            random.available = false
            random:paint()
        end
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

    -- Every card starts in preview. Only a uniquely matched, visible game
    -- button can receive a click. Locked captions stay behind the shield.
    local function enableRows(g, count, retries, state, reason, incomplete)
        self.rowRetries = nil
        if not self.direct then directNote.hidden = true end
        -- Manage can repaint the cards and read locks, but the game's
        -- buttons must stay in their original positions until it closes.
        if self.managerWindow or (count == 0 and not self.lastTask)
            or self.preview or self.blocked then return end
        if state then
            local attached, err = Native.attach(state, self, recall)
            if not attached then state, reason = nil, err end
        end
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
        if Log.enabled then
            local locked = 0
            for _ in pairs(state.locks) do locked = locked + 1 end
            Log.support(context .. ".matched", string.format("%d controls, %d unavailable, %d columns, %d full tiles.",
                #state.rows, locked, g.columns, g.capacity))
        end
        for _, slot in ipairs(self.slots) do
            slot.layer.clickthrough = slot.number ~= nil and not slot.blocked
        end
        guardGaps(g, count)
        shield.hidden = false
        syncShortcut()
        paintRecall()
        directNote.hidden = true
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

    -- A rebuild, search or closed dialog invalidates pending clicks.
    -- Random highlights a verified card, with no click or op invocation.
    function self:applyTaskAction()
        local request = self.pendingTask
        self.pendingTask = nil
        if not request then return end
        if request.fingerprint ~= self.fingerprint or not current() then return end
        local command = request.command
        if command == "random" then
            if not self:checkRows() then return end
            local index = Model.randomIndex(self.eligible)
            if not index then return end
            self.index, self.suggestion = index, true
            self.pendingOffset = nil
            if self.geometry then
                local g = self.geometry
                self.offset = ((index-1)//g.columns)*(g.size+g.gap)
            end
            self:render()
            return
        end
        if command == "manage" then
            self.pendingOffset = nil
            self:release()
            self:openManager(self.snapshot)
            return
        end
        if not Sort.change(preferences, command) then return end
        self.index, self.offset, self.pendingOffset = 1, 0, nil
        self.suggestion = nil
        self:release()
        refreshRecall(self.snapshot)
        if not self:layout() then toolbar(self.geometry, self.width - self.geometry.margin) end
        self:render()
    end

    -- Use the latest requested offset only if the same rows are still present.
    function self:applyScroll()
        local y = self.pendingOffset
        self.pendingOffset = nil
        if not y or y == self.offset or not current() then return end
        if self.direct and not self:checkRows() then return end
        self.offset = y
        self:render()
    end

    -- Recycle the visible slots as the list moves. Release the previous mapping
    -- before changing any labels and attach new targets only after painting.
    function self:render(keepPreview, retries)
        self:release()
        if not self.geometry then return end
        local state, reason, incomplete
        if not self.blocked and not keepPreview and self.status == "ready" then
            state, reason, incomplete = Native.prepare(api, controls.source, self, self.snapshot)
            self.locks = state and state.locks or {}
            if refreshRecall(self.snapshot) then self:layout() end
        end
        local g = self.geometry
        self.appliedRevision = preferences.revision
        -- Filter only after matching all controls, including unavailable
        -- rows outside the viewport.
        if self.status == "ready" then
            self.shown = Model.filter(self.snapshot.entries, self.query, preferences, false, self.locks)
        end
        local count = #self.shown
        self.index = math.max(1, math.min(count, self.index))
        local pitch = g.size + g.gap
        -- Round the bottom edge up to include a partially visible row.
        local rows = (count + g.columns - 1) // g.columns
        scrollbar(g, g.room, rows * pitch - g.gap)
        self.first = (self.offset // pitch) * g.columns + 1
        local lastRow = (self.offset + g.room + pitch - 1) // pitch
        local last = math.min(count, lastRow * g.columns)
        for i = 1, last - self.first + 1 do
            self.slots[i] = self.slots[i] or newSlot()
            positionSlot(self.slots[i], i, g)
        end
        message.hidden = count > 0
        message.content = count == 0 and (messages[self.status] or messages.unreadable) or ""
        if controls.portalOptions and count == 0 and self.status == "ready" then
            message.content = "No matches. Check search or portal filters."
        elseif options and count == 0 and self.status == "ready" then
            message.content = "No matches. Check search or Manage."
        end
        selectPreview(keepPreview)
        for i, slot in ipairs(self.slots) do
            local number = self.first + i - 1
            local entry = number <= last and slot.height > 0 and self.shown[number]
            if slot.number ~= number or not entry then slot.hovered = false end
            slot.number = entry and number or nil
            local blocked = entry and (entry.blocked or self.locks[entry.key]) or nil
            if slot.blocked ~= blocked then slot.skin = nil end
            slot.blocked = blocked
            -- Attuned portals keep their name and reason. Mask a locked
            -- card's art and caption without changing its native identity.
            slot.masked = blocked == "Locked" or blocked == "Unavailable"
            slot.layer.hidden = not entry
            slot.name.content = slot.masked and "???" or (entry and Model.displayName(entry, options) or "")
            if entry then slot.captionHeight = captionHeight(slot, g) end
            local suggested = self.suggestion and entry and number == self.index and not slot.blocked
            if suggested then
                if not slot.badge then
                    slot.band = api.Rectangle.new(slot.layer)
                    slot.band.clickthrough = true
                    slot.badge = label(slot.layer, "", true)
                    slot.badge.font, slot.badge.rgba = small, paper
                end
                slot.badge.content, slot.band.rgba = "Random pick", 0x815916F0
                place(slot.band, 2, 2, g.cardWidth-4, 19)
                place(slot.badge, 2, 2, g.cardWidth-4, 19)
            end
            if slot.badge then slot.band.hidden, slot.badge.hidden = not suggested, not suggested end
            local portrait = entry and (not blocked or slot.masked) and (entry.portrait or entry.name)
            local painted = icons:paint(api, slot, portrait, g.portrait)
            if slot.hasPicture ~= painted then slot.skin = nil end
            slot.hasPicture = painted
            if entry then highlight(slot) end
        end
        sort:MoveToFront()
        enableRows(g, math.max(0, last-self.first+1), retries or 2, state, reason, incomplete)
        if options then
            self.eligible = Model.eligibleIndices(self.shown, self.direct and self.direct.locks)
            random.available = #self.eligible > 0
            random:paint()
        end
        if not self.direct then paintRecall() end
    end

    function self:layout()
        local w, h = parent.width, parent.height
        if self.x ~= parent.x or self.y ~= parent.y or panel.width ~= w or panel.height ~= h then
            self.x, self.y = parent.x, parent.y
            place(panel, self.x, self.y, w, h)
        end
        local taskName = self.lastTask and self.lastTask.name
        if w == self.width and h == self.height and self.layoutTask == taskName then return false end
        self.layoutTask = taskName
        self.width, self.height = w, h
        -- Hosts can be zero-sized when their ready event first fires.
        if w <= 0 or h <= 0 then self.geometry = nil; return true end
        -- During a resize the host clips the content. Avoid negative child sizes.
        w, h = math.max(160, w), math.max(148, h)
        local area = Native.bounds(api, controls.source, parent)
        local g = measure(w, h, area)
        self.geometry = g
        local m, b, button = g.margin, g.border, g.button
        place(background, 0, 0, w, h)
        background:Clear()
        background:AddRectangle(0, 0, w, h, gold)
        background:AddRectangle(b, b, w - 2*b, h - 2*b, ink)
        local searchX = m
        local searchW = toolbar(g, w-m) - searchX
        background:AddRectangle(searchX, g.searchY, searchW, g.searchH, gold)
        local edge = 1
        background:AddRectangle(searchX + edge, g.searchY + edge, searchW - edge * 2, g.searchH - edge * 2, ink)
        place(search, searchX + edge, g.searchY + edge, searchW - edge * 2, g.searchH - edge * 2)
        search.text.font = regular
        place(message, m, g.top, g.inner, math.max(0, g.room))

        -- Leave the remaining footer space for the preview action or status.
        local actionX = m
        local randomWidth = 182
        if recall then
            local width = math.min(420,g.inner-randomWidth-14-106)
            recall:layout(m, g.footer, width, button)
            if width < 380 then recall.text.font = small end
            actionX = m+width+7
        end
        if random then
            random:layout(actionX,g.footer,randomWidth,button)
            actionX = actionX+randomWidth+7
        end
        locate:layout(actionX, g.footer, taskName and not g.large and 94 or 106, button)
        place(directNote, actionX, g.footer, w - m - actionX, button)
        return true
    end

    -- A search forces filtering even when the native list is unchanged.
    -- A resize or a new previous assignment only needs a fresh render.
    function self:update(snapshot, force)
        if snapshot.status == "closed" then return end
        -- Apply pending changes (including Unhide all) before checking
        -- the revision so the popup and Gallery agree on this draw.
        if self.managerWindow then self.managerWindow:update(snapshot) end
        self.snapshot = snapshot
        if not self.managerWindow and not self.pendingTask then pollOrder() end
        if self.appliedRevision ~= preferences.revision then
            force = true
            if self.geometry then toolbar(self.geometry, self.width - self.geometry.margin) end
        end
        local changedTask = refreshRecall(snapshot)
        local resized = self:layout()
        local fingerprint = Model.fingerprint(snapshot)
        local keep = self.preview ~= nil
        if force or fingerprint ~= self.fingerprint then
            self.fingerprint, self.status = fingerprint, snapshot.status
            search.emptyText = snapshot.portal and "Search for a Boss or Destination" or "Search for a Boss"
            self.index, self.shown, self.suggestion, self.pendingTask = 1, {}, nil, nil
            self.offset, self.pendingOffset = 0, nil
            keep = false
        elseif not resized and not changedTask then
            -- The caption fingerprint cannot tell us when a late control
            -- arrives. Check on at most two more normal logic refreshes.
            if self.rowRetries and self.geometry and not self.direct then
                self:render(false, self.rowRetries)
            end
            return
        end
        self:render(keep)
    end

    on(search, hooks.ONCONTENTCHANGED, function(_, _, content)
        self.query = content or search.content or ""
        self:update(readSource(), true)
    end)
    return self
end

-- Settings panels receive both pickers and their options. A live picker
-- supplies its overlay, reader, icons and its own preferences. On failure
-- destroy only the plugin layer created here, never its native parent.
function View.new(api, ids, parent, readSource, icons, controls)
    local panel = api.Layer.new(controls.overlay or parent)
    local ok, result = pcall(build, api, ids, parent, readSource, panel, icons, controls)
    if ok then return result end
    pcall(function() panel:Destroy() end)
    error(result)
end

return View
