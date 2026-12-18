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
local tick, supportDirty
Log.enabled = false

-- Read the opt-in flag at startup so early window events can be recorded.
-- The stored log itself loads on demand.
function Log.configure(db)
    local ok, saved = pcall(function() return db:GetBool("supportLogging") end)
    Log.enabled = ok and saved == true
end

-- A tick orders events within the running client. It cannot identify the
-- wall-clock time of a crash or establish ordering across separate launches.
function Log.setTick(value)
    if type(value) == "number" and value >= 0 then tick = value end
end

-- Keep the two latest support events useful even after eight warnings.
-- Beyond that, discard the oldest INFO before losing another error.
-- Apply the same policy when merging a previous session on first flush.
local function trim()
    while #entries > limit do
        local count, remove = 0, #entries
        for i, entry in ipairs(entries) do
            if entry.level == "INFO" then
                count = count + 1
                if count > 2 then remove = i end
            end
        end
        table.remove(entries, remove)
    end
end

-- One warning or error per operation code per load, until the user clears
-- the history. Only the fixed message belongs in the persisted line.
local function write(level, code, message, detail)
    if level ~= "INFO" then
        if reported[code] then return end
        reported[code] = true
    end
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
    trim()
    pending = true
end

-- Use a stable operation code for deduplication. The message is visible
-- to players, while detail may contain a raw exception from the client.
function Log.warn(code, message, detail)
    write("WARN", code, message, detail)
end

-- Recording a failure leaves recovery and UI teardown to the caller.
function Log.error(code, message, detail)
    write("ERROR", code, message, detail)
end

-- Only fixed status descriptions and numeric layout data belong here.
-- Never persist raw exceptions, search text, boss names or player data.
function Log.support(code, message)
    if not Log.enabled then return end
    if entries[1] and entries[1].code == code and entries[1].message == message then return end
    write("INFO", code, message)
end

-- Apply the opt-in immediately. Save the flag on the next flush so the
-- checkbox callback never needs to open the database.
function Log.setSupport(value)
    if value == nil then value = not Log.enabled end
    if value == Log.enabled then return end
    Log.enabled, supportDirty = value, true
    Log.support("support.enabled", "Recording window and row layout events.")
end

-- Storage and text export share the same bounded, public lines. Raw
-- exception details stay in memory and never enter either representation.
local function formattedLines(separator)
    local lines = {}
    for i, entry in ipairs(entries) do lines[i] = entry.line end
    return table.concat(lines, separator)
end

-- The copy field accepts a single line. Storage keeps one record per line.
function Log.exportText()
    return formattedLines(" | ")
end

-- Panel callbacks queue database work for the next flush.
function Log.requestLoad()
    if not loaded then loadRequested = true end
end

-- A clear targets only diagnostic history. Flush skips the deletion if
-- a new event is waiting to be saved on the same tick.
function Log.requestClear()
    if #entries > 0 then clearRequested = true end
end

-- Index 1 is the newest entry. Return the count with it so the log panel
-- can clamp the selected entry after a clear or a history merge.
function Log.entry(index)
    return entries[index], #entries
end

-- Distinguish in-memory history from a log the player can recover later.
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
        if #line <= 256 and line:sub(1, #tag) == tag and not line:find("[%c<>]") then
            local build, level, code, message = line:sub(#tag+1):match(
                "^(%d+%.%d+%.%d+)%] %[(%u+)%] ([%w%.]+) %- (.+)$")
            if level == "WARN" or level == "ERROR" or level == "INFO" then
                -- Records from earlier builds have no tick suffix.
                local savedTick = message:match(" %[tick (%d+)%]$")
                if savedTick then message = message:gsub(" %[tick %d+%]$", "") end
                entries[#entries+1] = {
                    version = build, level = level, code = code, message = message, line = line, tick = savedTick,
                }
                trim()
            end
        end
    end
    return true
end

-- Logic and shutdown own database access. A new warning can precede the
-- first read, so append older history behind the in-memory entries first.
function Log.flush(db)
    if supportDirty then
        supportDirty = false
        local ok, saved = pcall(function() return db:SetBool("supportLogging",Log.enabled) end)
        if not ok or not saved then
            Log.warn("support.save", "Support logging preference applies this session only.")
        end
    end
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
        local ok, saved = pcall(function() return db:SetString(key, formattedLines("\n")) end)
        unavailable = not ok or not saved
    end
end

return Log
