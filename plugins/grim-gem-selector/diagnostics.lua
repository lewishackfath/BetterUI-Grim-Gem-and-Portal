-- Keep the last eight fixed messages in the plugin's own PersistentDB.
-- Hooks only touch Lua state. The only client call in flush is to storage.
local Log = {pluginName = "BetterUI - Grim Gem and Portal"}
-- The packager checks this against plugin.json. Keep the same storage key
-- across releases so each saved entry retains the version that wrote it.
local version = "1.0.0"
local tag = "[" .. Log.pluginName .. " "
local prefix = tag .. version .. "] "
local key, limit = "diagnostics.v1", 8
local reported, entries, pending = {}, {}, false
local loaded, loadRequested, clearRequested, unavailable
local tick

-- The client supplies a monotonic logic tick, not a wall-clock timestamp.
-- Late reports can be compared with client uptime in the macOS crash log.
function Log.setTick(value)
    if type(value) == "number" and value >= 0 then tick = value end
end

-- One warning or error per operation code per load, until the user clears
-- the history. Only the fixed message belongs in the persisted line.
local function write(level, code, message, detail)
    if reported[code] then return end
    reported[code] = true
    local line = prefix .. "[" .. level .. "] " .. code .. " - " .. message
    if tick then line = line .. " [tick " .. tick .. "]" end
    local entry = {
        version = version, level = level, code = code, message = message, line = line, tick = tick,
    }
    -- Keep technical context available for in-memory inspection only.
    -- A warning during teardown must never call the client console.
    if type(detail) == "string" and detail ~= "" then
        local reason = detail:gsub("%c+", " "):gsub('%[string ".-"%]', "Lua")
        entry.detail = reason:sub(1, 160)
    end
    table.insert(entries, 1, entry)
    if #entries > limit then table.remove(entries) end
    pending = true
end

function Log.warn(code, message, detail)
    write("WARN", code, message, detail)
end

function Log.error(code, message, detail)
    write("ERROR", code, message, detail)
end

function Log.requestLoad()
    if not loaded then loadRequested = true end
end

function Log.requestClear()
    if #entries > 0 then clearRequested = true end
end

function Log.entry(index)
    return entries[index], #entries
end

function Log.status()
    local scope = unavailable and "Session log" or "Local log"
    return scope .. " (" .. #entries .. "/" .. limit .. ")"
end

local function loadHistory(db)
    local ok, stored = pcall(function() return db:GetString(key) end)
    if not ok then return false end
    if stored == nil then return true end
    if type(stored) ~= "string" or #stored > 2048 then return false end
    -- Preserve existing v1 records behind any new warnings. Reject control
    -- characters and formatting tags before text reaches a client widget.
    for line in stored:gmatch("[^\n]+") do
        if #entries >= limit then break end
        if #line <= 256 and line:sub(1, #tag) == tag and not line:find("[%c<>]") then
            local build, level, code, message = line:sub(#tag+1):match(
                "^(%d+%.%d+%.%d+)%] %[(%u+)%] ([%w%.]+) %- (.+)$")
            if level == "WARN" or level == "ERROR" then
                -- Records from earlier builds have no tick suffix.
                local savedTick = message:match(" %[tick (%d+)%]$")
                if savedTick then message = message:gsub(" %[tick %d+%]$", "") end
                entries[#entries+1] = {
                    version = build, level = level, code = code, message = message, line = line, tick = savedTick,
                }
            end
        end
    end
    return true
end

-- Logic and shutdown own database access. A new warning can precede the
-- first read, so append older history behind the in-memory entries first.
function Log.flush(db)
    if not pending and not loadRequested and not clearRequested then return end
    if clearRequested then
        clearRequested = false
        -- A new error on the same tick takes priority over clearing history.
        -- Never use PersistentDB:Clear() as it would also erase preferences.
        if not pending then
            local ok, deleted = pcall(function() return db:Delete(key) end)
            Log.clearFailed = not ok or not deleted
            if not Log.clearFailed then
                entries, reported, loaded, unavailable = {}, {}, true, false
            end
        end
    end
    loadRequested = false
    if not loaded then
        loaded = true
        unavailable = not loadHistory(db)
    end
    if not pending then return end
    pending = false
    if not unavailable then
        local lines = {}
        for i, entry in ipairs(entries) do lines[i] = entry.line end
        local ok, saved = pcall(function() return db:SetString(key, table.concat(lines, "\n")) end)
        unavailable = not ok or not saved
    end
end

return Log
