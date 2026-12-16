-- Pure sorting/filtering. No game objects, static boss catalogue, or actions.
local Model = {}

-- The reader's list stays in native identity order for validation. Sort a
-- copy for display and match both destination and boss names as literal text.
function Model.filter(entries, query)
    local search = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local result = {}
    for _, entry in ipairs(entries) do
        if entry.name:lower():find(search, 1, true)
            or (entry.portrait and entry.portrait:lower():find(search, 1, true)) then
            result[#result + 1] = entry
        end
    end
    table.sort(result, function(a, b)
        local left, right = a.name:lower(), b.name:lower()
        if left == right then return a.key < b.key end
        return left < right
    end)
    return result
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
