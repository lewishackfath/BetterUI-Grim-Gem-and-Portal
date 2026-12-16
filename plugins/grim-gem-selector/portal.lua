-- War's Retreat, PVM_PORTAL_MANAGEMENT. Never infer a destination from
-- its position. Only destinations present in the open list can appear.
local portraits = require("portraits")
local INTERFACE = 645
local Portal = {
    name = "Portal Attunement", viewKey = "portalView", interfaceID = INTERFACE,
    outerID = 2, borderID = 16, title = {INTERFACE, 5},
    controlID = 12, viewportID = 14, directCaption = "Click to attune",
}

-- The portal can name a dungeon or encounter instead of its Reaper boss.
-- Keep the original destination label and allow searching by either name.
local aliases = {
    ["Araxxor"] = "Araxxi",
    ["Araxyte hive"] = "Araxxi",
    ["Barrows"] = "The Barrows Brothers",
    ["Barrows Brothers"] = "The Barrows Brothers",
    ["Barrows: Rise of the Six"] = "The Barrows: Rise of the Six",
    ["Rise of the Six"] = "The Barrows: Rise of the Six",
    ["Fight Caves"] = "TzTok-Jad",
    ["TzHaar Fight Cave"] = "TzTok-Jad",
    ["Fight Kiln"] = "Har-Aken",
    ["Twin Furies"] = "The Twin Furies",
    ["Vindicta"] = "Vindicta & Gorvek",
    ["Telos, the Warden"] = "Telos",
    ["Solak"] = "Solak, Guardian of the Grove",
    ["Temple of Aminishi"] = "Seiryu the Azure Serpent",
    ["The Temple of Aminishi"] = "Seiryu the Azure Serpent",
    ["Dragonkin Laboratory"] = "Black Stone Dragon",
    ["The Dragonkin Laboratory"] = "Black Stone Dragon",
    ["Shadow Reef"] = "The Ambassador",
    ["The Shadow Reef"] = "The Ambassador",
    ["Raksha"] = "Raksha, the Shadow Colossus",
    ["Kerapac"] = "Kerapac, the bound",
    ["TzekHaar Front"] = "TzKal-Zuk",
    ["The Zamorakian Undercity"] = "Zamorak, Lord of Chaos",
    ["Zamorakian Undercity"] = "Zamorak, Lord of Chaos",
    ["Zamorak"] = "Zamorak, Lord of Chaos",
    ["Rasial"] = "Rasial, the First Necromancer",
    ["Vorkath"] = "Zemouregal & Vorkath",
    ["Fort Forinthry"] = "Zemouregal & Vorkath",
    ["Sanctum of Rebirth"] = "Nakatra, Devourer Eternal",
    ["Gate of Elidinis"] = "The Gate of Elidinis",
    ["Amascut"] = "Amascut, the Devourer",
    ["Ivar"] = "Ivar, King of Bones",
    ["Silverquill"] = "Silverquill, the Dreadhog",
    ["Ghrazi Blood Knights"] = "The Ghrazi Blood Knights",
}

local function normal(name)
    return name:lower():gsub("&", "and"):gsub("[^%w]", "")
end
local artwork = {}
for name in pairs(portraits) do artwork[normal(name)] = name end
for name, boss in pairs(aliases) do artwork[normal(name)] = boss end

-- PVM_PORTAL_DESTINATION column 1 -> column 3. These keys identify
-- attunements, never button positions, row IDs or actions.
local destinations = {
    [1] = "Bork",
    [2] = "Glacor cavern",
    [3] = "Tormented demons",
    [4] = "Airut peninsula",
    [5] = "Giant mole",
    [6] = "Barrows",
    [7] = "Dagannoth Kings",
    [8] = "Corporeal beast",
    [9] = "King Black Dragon",
    [10] = "Queen Black Dragon",
    [11] = "Kalphite Queen",
    [12] = "Kalphite King",
    [13] = "Commander Zilyana",
    [14] = "General Graardor",
    [15] = "Kree'arra",
    [16] = "K'ril Tsutsaroth",
    [17] = "Nex",
    [18] = "Legiones",
    [19] = "Araxyte hive",
    [20] = "Vorago",
    [21] = "Gregorovic",
    [22] = "Helwyr",
    [23] = "The Twin Furies",
    [24] = "Vindicta & Gorvek",
    [25] = "Telos",
    [26] = "The Magister",
    [27] = "Solak, Guardian of the Grove",
    [28] = "Temple of Aminishi",
    [29] = "Dragonkin Laboratory",
    [30] = "Shadow Reef",
    [31] = "Liberation of Mazcab",
    [32] = "TzHaar Fight Caves",
    [33] = "TokHaar Fight Kiln",
    [34] = "Raksha",
    [35] = "Rex Matriarchs",
    [36] = "Kerapac",
    [37] = "Arch-Glacor",
    [38] = "Croesus",
    [39] = "TzKal-Zuk",
    [40] = "The Zamorakian Undercity",
    [41] = "Rasial's Citadel",
    [42] = "Fort Forinthry (Zemouregal & Vorkath)",
    [43] = "Sanctum of Rebirth",
    [44] = "The Gate of Elidinis",
    [45] = "Amascut",
    [46] = "Flesh-hatcher Mhekarnahz",
    [47] = "Ivar",
    [48] = "Silverquill",
    [49] = "The Ghrazi Blood Knights",
}

local function readSlot(key)
    return var.VarPlayer[key].value
end

-- Only use a full name or its unique known boss alias. This also covers
-- the shortened Fort Forinthry caption and never conflates Nex and AoD.
local function markAttuned(entries, code)
    -- Zero is an empty slot. An unknown nonzero code is ambiguous, so the
    -- caller must disable direct selection even if the other slot matched.
    if code == 0 then return true end
    local name = destinations[code]
    if not name then return false end
    local key = normal(name)
    local boss = artwork[key] or artwork[normal(name:gsub("%s*%(.*$", ""))]
    local hit
    for _, entry in ipairs(entries) do
        if normal(entry.name:gsub("^%d+[%.%)]%s*", "")) == key
            or (boss and entry.portrait == boss) then
            if hit then return false end
            hit = entry
        end
    end
    if not hit then return false end
    hit.blocked = "Already attuned"
    return true
end

local function component(api, id, parent, kind)
    local node = api.Interfaces:GetComponent(INTERFACE, id)
    if not node or node.interfaceID ~= INTERFACE or node.staticID ~= id
        or node.type ~= (kind or api.ComponentType.LAYER)
        or node.isRestricted ~= false or node.visibleGlobal ~= true then return end
    if parent and (not node.parent or node.parent.interfaceID ~= INTERFACE
        or node.parent.staticID ~= parent) then return end
    return node
end

function Portal.hosts(api)
    local root, outer = component(api, 0), component(api, 2, 0)
    local header, viewport = component(api, 16, 0), component(api, 14, 13)
    if not root or not outer or not header or not viewport
        or not component(api, 3, 2) or not component(api, 5, 3, api.ComponentType.LABEL)
        or not component(api, 6, 2) or not component(api, 13, 6) then return end
    if outer.width < 320 or outer.height < 180 or outer.x < 0 or outer.y < 26
        or header.x ~= 0 or header.y ~= 0 or header.width ~= root.width
        or outer.x + outer.width > header.width or outer.y + outer.height > header.height
        or viewport.width <= 0 or viewport.height <= 0 then return end
    return outer, header, viewport, root
end

local function unavailable(status, reason)
    return {status = status, entries = {}, mismatch = reason}
end

function Portal.cleanCaption(text)
    return (text:gsub("<br>", " "):gsub("<[^>]*>", "")
        :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- A portal's text can be inset or shortened to make room for an icon.
-- Compare the caption centre and left edge with the actual button, not
-- the right edge of the text box. Both layers use viewport coordinates.
function Portal.matchesControl(entry, x, y, width, height)
    if width <= 0 or height <= 0 then return false end
    local cx, cy = entry.x + entry.width / 2, entry.y + entry.height / 2
    return math.abs(cy - (y + height / 2)) < height / 2
        and entry.x >= x - 6 and entry.x < x + width / 2
        and cx > x and cx < x + width
        and entry.height <= height + 8
end

-- Some client layouts colour a disabled caption inline, others tint
-- the label. A muted colour can only veto a click, never permit one.
local function muted(content, rgba)
    local rgb = tonumber(content:match("^%s*<col=(%x%x%x%x%x%x)>") or "", 16)
    if not rgb and type(rgba) == "number" then rgb = rgba >> 8 end
    if not rgb then return false end
    local r, g, b = (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255
    local high = math.max(r,g,b)
    return high < 192 and high - math.min(r,g,b) <= 18
end

local function inspect(api)
    if not api.Interfaces:GetInterface(INTERFACE) then return unavailable("closed") end
    local root = api.Interfaces:GetComponent(INTERFACE, 0)
    if not root or not root.visibleGlobal then return unavailable("closed") end
    local _, _, viewport = Portal.hosts(api)
    if not viewport then return unavailable("changed", "portal frame or scrolling layer unavailable") end

    local visited, candidates, slots = 0, {}, {}
    local function scan(parent, x, y, prefix, depth)
        -- Never nest client iterators or read properties in a native
        -- callback. Process the handles once the iterator has returned.
        local children = {}
        parent:IterateDynamicComponents(function(child)
            visited = visited + 1
            children[#children + 1] = child
            return visited > 2000
        end)
        if visited > 2000 then error("portal component limit") end
        local function consider(child)
            if child.interfaceID ~= INTERFACE or child.visibleGlobal ~= true
                or child.isRestricted ~= false then return end
            local kind = child.type
            if kind ~= api.ComponentType.LABEL and kind ~= api.ComponentType.LAYER then return end
            local key = prefix .. ":" .. child.categoryID .. ":" .. child.dynamicID
            local left, top = x + child.x, y + child.y
            if kind == api.ComponentType.LAYER then
                if depth < 4 then scan(child, left, top, key, depth + 1) end
                return
            end
            local content = child.content
            if type(content) ~= "string" then return end
            local name = Portal.cleanCaption(content)
            local w, h = child.width, child.height
            if #name > 120 or not name:find("%a") or name:find("[%c]")
                or left < 0 or top < 0 or w <= 0 or h <= 0 then return end
            local label = name:gsub("^%d+[%.%)]%s*", "")
            -- Native captions may truncate a parenthetical boss name.
            local portrait = artwork[normal(label)] or artwork[normal(label:gsub("%s*%(.*$", ""))]
            -- Accept portal-only destinations in the same name column as
            -- recognised bosses, keeping costs and other columns out.
            local slot = table.concat({prefix:match("^%d+:%d+"), left, w, h}, ":")
            if not portrait and name:match("^%d") then return end
            if portrait then slots[slot] = true end
            candidates[#candidates + 1] = {key = key, name = name, portrait = portrait,
                muted = muted(content, child.rgba),
                x = left, y = top, width = w, height = h, slot = slot}
        end
        for _, child in ipairs(children) do consider(child) end
    end
    -- Prefer the original captions. Some control layers repeat them, and
    -- those controls move when the player filters or pages through the grid.
    for _, id in ipairs({11, 12}) do
        local layer = component(api, id, 14)
        if layer then scan(layer, layer.x, layer.y, INTERFACE .. ":" .. id, 0) end
        if next(slots) then break end
    end
    if not next(slots) then scan(viewport, 0, 0, INTERFACE .. ":14", 0) end
    local entries, positions, names = {}, {}, {}
    for _, row in ipairs(candidates) do
        if slots[row.slot] then
            local position = row.x .. ":" .. row.y
            local name = row.name:lower()
            if names[name] or positions[position] then
                return unavailable("changed", "ambiguous destination rows")
            end
            names[name], positions[position] = true, true
            row.slot = nil
            entries[#entries+1] = row
        end
    end
    if #entries == 0 then
        return unavailable("empty", "645 list has " .. visited .. " components, "
            .. #candidates .. " text labels and no recognised destinations")
    end
    table.sort(entries, function(a, b) return a.key < b.key end)
    -- Both slots can veto the same visible destination. If either cannot
    -- be reconciled with this list, Native.attach must stay in preview.
    local firstOK, first = pcall(readSlot, "PVM_HUB_PORTAL_1")
    local secondOK, second = pcall(readSlot, "PVM_HUB_PORTAL_2")
    local knownFirst = firstOK and markAttuned(entries, first)
    local knownSecond = secondOK and markAttuned(entries, second)
    -- Only use relative dimming when this list has a brighter reference
    -- row. A uniformly dark theme provides no evidence of a disabled row.
    local hasBright = false
    for _, row in ipairs(entries) do
        if not row.muted then hasBright = true; break end
    end
    for _, row in ipairs(entries) do
        if hasBright and row.muted and not row.blocked then row.blocked = "Unavailable" end
    end
    return {status = "ready", entries = entries, portal = true,
        uncertain = not (knownFirst and knownSecond)}
end

function Portal.read(api)
    local ok, snapshot = pcall(inspect, api)
    if ok then return snapshot end
    return unavailable("unreadable", tostring(snapshot))
end

return Portal
