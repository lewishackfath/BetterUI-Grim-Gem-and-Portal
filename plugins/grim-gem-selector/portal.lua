-- War's Retreat, PVM_PORTAL_MANAGEMENT. Never infer a destination from
-- its position. Only destinations present in the open list can appear.
local portraits = require("portraits")
local Model = require("model")
local INTERFACE = 645
-- The native portal greys out the label itself. This signal survives
-- colour tags in the caption and lists where every destination is grey.
local DISABLED_RGB = 0x8E8E8E
local Portal = {
    name = "Portal Attunement", viewKey = "portalView", interfaceID = INTERFACE,
    outerID = 2, borderID = 16, title = {INTERFACE, 5},
    captionID = 11, controlID = 12, viewportID = 14,
}

-- The portal can name a dungeon or encounter instead of its Reaper boss.
-- Keep the original destination label and allow searching by either name.
local aliases = require("boss_search").portraits

local function normal(name)
    return name:lower():gsub("&", "and"):gsub("[^%w]", "")
end
local artwork = {}
for name in pairs(require("model_profiles")) do artwork[normal(name)] = name end
for name in pairs(portraits) do artwork[normal(name)] = name end
for name, boss in pairs(aliases) do artwork[normal(name)] = boss end

-- PVM_PORTAL_DESTINATION column 1 -> column 3. These keys identify
-- attunements, never button positions, row IDs or actions.
-- Additional fields are BSLAY_KILLS_ suffixes. Check every mode that
-- could qualify, including alternate bosses sharing a portal. Only the
-- final boss counts for an Elite Dungeon. Never infer a lock from artwork.
local function destination(name, ...)
    local counters = {...}
    for i, suffix in ipairs(counters) do counters[i] = "BSLAY_KILLS_" .. suffix end
    return {name=name, counters=counters}
end

local destinations = {
    [1] = destination("Bork"),
    [2] = destination("Glacor cavern"),
    [3] = destination("Tormented demons"),
    [4] = destination("Airut peninsula"),
    [5] = destination("Giant mole", "GIANTMOLE", "GIANTMOLE_HARDMODE"),
    [6] = destination("Barrows", "BARROWS", "BARROWSROTS"),
    [7] = destination("Dagannoth Kings", "DAGANNOTHKINGS"),
    [8] = destination("Corporeal beast", "CORPBEAST"),
    [9] = destination("King Black Dragon", "KINGBLACKDRAGON"),
    [10] = destination("Queen Black Dragon", "QUEENBLACKDRAGON"),
    [11] = destination("Kalphite Queen", "KALPHITEQUEEN"),
    [12] = destination("Kalphite King", "KALPHITEKING"),
    [13] = destination("Commander Zilyana", "GWD_ZILYANA", "GWD_ZILYANA_HARDMODE"),
    [14] = destination("General Graardor", "GWD_GRAARDOR", "GWD_GRAARDOR_HARDMODE"),
    [15] = destination("Kree'arra", "GWD_KREEARRA", "GWD_KREEARRA_HARDMODE"),
    [16] = destination("K'ril Tsutsaroth", "GWD_KRIL", "GWD_KRIL_HARDMODE"),
    [17] = destination("Nex", "GWD_NEX", "NEX2"),
    [18] = destination("Legiones", "LEGIONES"),
    [19] = destination("Araxyte hive", "ARAXXI"),
    [20] = destination("Vorago", "VORAGO", "VORAGO_HARDMODE"),
    [21] = destination("Gregorovic", "SLISKE", "SLISKE_HARDMODE"),
    [22] = destination("Helwyr", "HELWYR", "HELWYR_HARDMODE"),
    [23] = destination("The Twin Furies", "TWINDEMONS", "TWINDEMONS_HARDMODE"),
    [24] = destination("Vindicta & Gorvek", "VINDICTA", "VINDICTA_HARDMODE"),
    [25] = destination("Telos", "GWD2_SOLO_BOSS"),
    [26] = destination("The Magister", "MENAPHOS_SLAYER_BOSS"),
    [27] = destination("Solak, Guardian of the Grove", "SOLAK"),
    [28] = destination("Temple of Aminishi", "DUNGEON_AMINISHI3"),
    [29] = destination("Dragonkin Laboratory", "DUNGEON_DRAGONFORT3"),
    [30] = destination("Shadow Reef", "DUNGEON_ULTHVEN3"),
    [31] = destination("Liberation of Mazcab", "BEASTMASTER", "YAKAMARU"),
    [32] = destination("TzHaar Fight Caves", "JAD"),
    [33] = destination("TokHaar Fight Kiln", "HARAKEN"),
    [34] = destination("Raksha", "DINO_BOSS_SOLO", "DINO_BOSS_DUO"),
    [35] = destination("Rex Matriarchs", "REXKINGS"),
    [36] = destination("Kerapac", "EGWD_JAS_BOSS", "EGWD_JAS_BOSS_HARDMODE"),
    [37] = destination("Arch-Glacor", "EGWD_WEN_BOSS", "EGWD_WEN_BOSS_HARDMODE"),
    [38] = destination("Croesus", "EGWD_BIK_BOSS"),
    [39] = destination("TzKal-Zuk", "EGWD_FUL_BOSS", "EGWD_FUL_BOSS_HARDMODE"),
    [40] = destination("The Zamorakian Undercity", "EGWD_ZAMORAK_BOSS"),
    [41] = destination("Rasial's Citadel", "HERMOD_BOSS", "RASIAL_BOSS"),
    [42] = destination("Fort Forinthry (Zemouregal & Vorkath)", "FORT_BOSS_ZEMO_VORKATH", "FORT_BOSS_ZEMO_VORKATH_HARD"),
    [43] = destination("Sanctum of Rebirth", "RAID_REBIRTH1_SLAYER_MASTER_BOSS", "RAID_REBIRTH1_SLAYER_MASTER_BOSS_HARDMODE"),
    [44] = destination("The Gate of Elidinis", "ELIDINIS_BOSS"),
    [45] = destination("Amascut", "AMASCUT_BOSS", "AMASCUT_BOSS_HARDMODE"),
    [46] = destination("Flesh-hatcher Mhekarnahz", "STALKER_BOSS"),
    [47] = destination("Ivar", "WENDLE_GIANT_BOSS"),
    [48] = destination("Silverquill", "WENDLE_HEDGEHOG_BOSS"),
    [49] = destination("The Ghrazi Blood Knights", "BLOOD_KNIGHT_BOSS", "BLOOD_KNIGHT_BOSS_HARDMODE"),
}

local byName = {}
for _, location in pairs(destinations) do
    byName[normal(location.name)] = location
    if location.name:match("^The ") then
        byName[normal(location.name:sub(5))] = location
    end
end
byName[normal("Fort Forinthry")] = destinations[42]
byName[normal("Amascut, the Devourer")] = destinations[45]

local function readPlayerValue(key)
    local field = var.VarPlayer[key]
    if field then return field.value end
end

local function eclipseFinished()
    local quest = config and config.Quest and config.Quest.QUEST_DESERT_FINALE
    if quest then return quest.hasFinishedQuest end
end

-- Some locked rows have a bright caption and a normal-looking action.
-- Progress can only add a lock, never grant access. Missing data is not
-- zero. In that case keep the native checks and any attunement veto.
local function progressionLocked(entry)
    local name = entry.name:gsub("^%d+[%.%)]%s*", "")
    local location = byName[normal(name)]
    -- The client can truncate the parenthetical part of this caption.
    if not location and name:match("^Fort Forinthry%s*%(") then location = destinations[42] end
    if not location or #location.counters == 0 then return false end
    if location == destinations[45] then
        -- Amascut was shown as selectable before Eclipse of the Heart.
        -- Only a confirmed incomplete quest adds a veto. Completing it
        -- still leaves both kill counters and the native checks in force.
        local ok, complete = pcall(eclipseFinished)
        if ok and complete == false then return true end
    end
    for _, key in ipairs(location.counters) do
        local ok, value = pcall(readPlayerValue, key)
        if not ok or value ~= 0 then return false end
    end
    return true
end

-- Only use a full name or its unique known boss alias. This also covers
-- the shortened Fort Forinthry caption and never conflates Nex and AoD.
local function markAttuned(entries, code)
    -- Zero is an empty slot. An unknown nonzero code is ambiguous, so the
    -- caller must disable direct selection even if the other slot matched.
    if code == 0 then return true end
    local location = destinations[code]
    if not location then return false end
    local name = location.name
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
    if not node then return nil, "missing" end
    if node.interfaceID ~= INTERFACE or node.staticID ~= id
        or node.type ~= (kind or api.ComponentType.LAYER) or node.isRestricted ~= false then return end
    -- A loaded portal can stay in memory with its destination list hidden.
    -- Check visibility before looking at the structure of a retiring layer.
    if node.visibleGlobal ~= true then return nil, "hidden" end
    if parent and (not node.parent or node.parent.interfaceID ~= INTERFACE
        or node.parent.staticID ~= parent) then return end
    return node
end

-- Check parents before children. A hidden branch is not an open picker.
-- A missing or incompatible component in a visible branch needs a diagnostic.
local required = {
    {0, nil, "root"}, {16, 0, "border"}, {2, 0, "content"},
    {6, 2, "list"}, {13, 6, "scroll container"}, {14, 13, "scrolling layer"},
    {3, 2, "prompt container"}, {5, 3, "prompt"},
}

local function frame(api)
    local nodes = {}
    for _, part in ipairs(required) do
        local id, parent, name = table.unpack(part,1,3)
        local node, state = component(api,id,parent,id == 5 and api.ComponentType.LABEL)
        if not node then
            if state == "hidden" or (id == 0 and state == "missing") then return end
            return nil, string.format("Portal %s (%d) did not match.",name,id)
        end
        nodes[id] = node
    end
    local root, outer, header, viewport = nodes[0],nodes[2],nodes[16],nodes[14]
    if outer.width < 320 or outer.height < 180 or outer.x < 0 or outer.y < 26 then
        return nil, "Portal content size or position did not match."
    end
    if header.x ~= 0 or header.y ~= 0 or header.width ~= root.width
        or outer.x + outer.width > header.width or outer.y + outer.height > header.height then
        return nil, "Portal border did not fit the content."
    end
    if viewport.width <= 0 or viewport.height <= 0 then
        return nil, "Portal scrolling layer has no visible area."
    end
    return nodes
end

-- Match the host order used by the Grim Gem reader so task_window can
-- handle either dialog through the same content, border, viewport and root.
function Portal.hosts(api)
    local nodes = frame(api)
    if nodes then return nodes[2],nodes[16],nodes[14],nodes[0] end
end

local function unavailable(status, reason)
    return {status = status, entries = {}, mismatch = reason,
        reason = status == "changed" and reason or nil}
end

-- Portal labels can wrap. Turn a break into a space before removing tags
-- so the same destination matches on both narrow and wide frames.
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

-- Collect possible captions first, then keep only columns anchored by
-- recognised destinations. The final snapshot contains no native handles.
local function inspect(api, list)
    if not api.Interfaces:GetInterface(INTERFACE) then return unavailable("closed") end
    local nodes, reason = frame(api)
    if not nodes then return unavailable(reason and "changed" or "closed", reason) end
    local viewport = nodes[14]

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
            if child.interfaceID ~= INTERFACE or child.isRestricted ~= false then return end
            local kind = child.type
            if kind ~= api.ComponentType.LABEL and kind ~= api.ComponentType.LAYER then return end
            local key = prefix .. ":" .. child.categoryID .. ":" .. child.dynamicID
            local part = list and list.labels[key]
            if child.visibleGlobal ~= true and not (part and part.node == child and part.hidden and child.hidden) then return end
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
                blocked = child.rgb == DISABLED_RGB and "Unavailable" or nil,
                muted = Model.muted(content, child.rgba),
                x = left, y = top, width = w, height = h, slot = slot}
        end
        for _, child in ipairs(children) do consider(child) end
    end
    -- Prefer the original captions. Some control layers repeat them, and
    -- those controls move when the player filters or scrolls through the grid.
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
    -- be reconciled with this list, Native.prepare refuses direct selection.
    local firstOK, first = pcall(readPlayerValue, "PVM_HUB_PORTAL_1")
    local secondOK, second = pcall(readPlayerValue, "PVM_HUB_PORTAL_2")
    local knownFirst = firstOK and markAttuned(entries, first)
    local knownSecond = secondOK and markAttuned(entries, second)
    Model.markMuted(entries, "Unavailable")
    for _, entry in ipairs(entries) do
        if not entry.blocked and progressionLocked(entry) then entry.blocked = "Unavailable" end
    end
    return {status = "ready", entries = entries, portal = true,
        uncertain = not (knownFirst and knownSecond)}
end

-- An exception invalidates the entire read. A partial list
-- could otherwise attach a destination to the wrong control.
function Portal.read(api,list)
    local ok, snapshot = pcall(inspect, api,list)
    if ok then return snapshot end
    return unavailable("unreadable", tostring(snapshot))
end

return Portal
