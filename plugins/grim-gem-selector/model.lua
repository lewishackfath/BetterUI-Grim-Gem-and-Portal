-- Pure sorting/filtering. No game objects, static boss catalogue, or actions.
local Model = {}
local Sort = require("sort_order")
local Search = require("boss_search")

-- The display label must never replace the original caption in a native
-- match, portrait lookup, saved assignment or hidden-boss preference.
function Model.displayName(entry, options)
    if options and options.dropThe then
        return (entry.name:gsub("^[Tt][Hh][Ee]%s+(.+)$", "%1"))
    end
    return entry.name
end

-- A disabled label may be grey in its markup or in its component tint.
-- A uniformly dim theme alone is not evidence that any row is locked.
function Model.muted(content, rgba)
    local rgb = tonumber(content:match("^%s*<col=(%x%x%x%x%x%x)>") or "", 16)
    if not rgb and type(rgba) == "number" then rgb = rgba >> 8 end
    if not rgb then return false end
    local r, g, b = (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255
    local high = math.max(r,g,b)
    return high < 192 and high - math.min(r,g,b) <= 18
end

-- This check needs a bright peer for comparison. Preserve stronger signals
-- such as an explicit disabled colour or an existing attunement.
function Model.markMuted(entries, reason)
    local hasBright = false
    for _, row in ipairs(entries) do
        if not row.muted then hasBright = true; break end
    end
    if not hasBright then return end
    for _, row in ipairs(entries) do
        if row.muted and not row.blocked then row.blocked = reason end
    end
end

-- Sort a copy. Manage always includes hidden and locked names so that
-- even an empty selection can be recovered without resetting preferences.
function Model.filter(entries, query, options, managing, locks)
    local matches = Search.matcher(query)
    local result = {}
    for _, entry in ipairs(entries) do
        local hidden = options and options.hidden and not managing and (options.hidden[entry.name]
            or (options.hideLocked and (entry.blocked or (locks and locks[entry.key]))))
        if not hidden and matches(entry) then
            result[#result + 1] = entry
        end
    end
    table.sort(result, function(a, b)
        if options and options.chronological then
            local earlier = Sort.earlier(a, b, options.descending)
            if earlier ~= nil then return earlier end
        end
        local left = Model.displayName(a, options):lower()
        local right = Model.displayName(b, options):lower()
        if left == right then left, right = a.name:lower(), b.name:lower() end
        if left == right then return a.key < b.key end
        if options and options.descending and not options.chronological then return left > right end
        return left < right
    end)
    return result
end

-- Build indices across the full filtered list. Only a verified mapping can
-- supply the lock table. This list also controls the button's grey state.
function Model.eligibleIndices(shown, locks)
    local eligible = {}
    if not locks then return eligible end
    for index, entry in ipairs(shown) do
        if not entry.blocked and not locks[entry.key] then eligible[#eligible+1] = index end
    end
    return eligible
end

function Model.randomIndex(eligible)
    local count = #eligible
    if count == 0 then return end
    -- RuneScape's random() returns a float. Clamp the upper endpoint.
    if type(random) == "function" then
        return eligible[math.min(count, 1 + math.floor(random(0, count)))]
    end
    return eligible[math.random(count)]
end

-- Compare labels, geometry and availability in native identity order.
-- The same visible names with new slot locks must invalidate the click map.
function Model.fingerprint(snapshot)
    local parts = { snapshot.status, snapshot.uncertain and "preview" or "" }
    for _, entry in ipairs(snapshot.entries) do
        parts[#parts + 1] = table.concat({ entry.key, entry.name, entry.x, entry.y, entry.width, entry.height,
            entry.blocked or "" }, "\31")
    end
    return table.concat(parts, "\30")
end

-- Resizing can move the same tasks between one and two columns. Only
-- accept the new positions when every sorted identity still agrees.
function Model.sameTasks(before, after)
    if before.status ~= "ready" or after.status ~= "ready" or #before.entries ~= #after.entries then
        return false
    end
    for i, entry in ipairs(before.entries) do
        local other = after.entries[i]
        if entry.key ~= other.key or entry.name ~= other.name then return false end
    end
    return true
end

return Model
