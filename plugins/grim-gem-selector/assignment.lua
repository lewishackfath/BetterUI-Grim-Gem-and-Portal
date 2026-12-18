-- Remember only a live Reaper task observed outside the picker. Neither a
-- card preview nor a trip to the standard list proves a task was accepted.
local Assignment = {}
local Log = require("diagnostics")
-- Convert the assignment enum's spelling to the exact picker captions.
-- An unmatched name leaves the shortcut unavailable.
local names = {
    ["Nex: Angel of Death"] = "Nex, Angel of Death",
    ["Seiryu, the Azure Serpent"] = "Seiryu the Azure Serpent",
}

-- Only assignment history is character-specific. The other picker settings
-- use shared keys. Wait for a display name before reading or saving history.
local function characterKey()
    if not Player or not Player.IsAvailable() then return end
    local player = Player.GetEntity()
    local name = player and player.displayName
    if type(name) == "string" and name:find("%S") then
        return "lastReaper." .. name:lower():gsub(" ", "_")
    end
end

local function activeTask()
    local vars = var.VarPlayer
    local target = vars.BSLAY_TARGET.value
    local left = vars.BSLAY_KILLS_LEFT.value
    if type(target) ~= "number" or type(left) ~= "number" then error("Missing task values") end
    if target <= 0 or left <= 0 then return end
    local name = config.Enum.BSLAY_ASSIGNMENT_TO_STRING:GetOutputValue(target)
    if type(name) ~= "string" or name == "No Task" or name == "" then return end
    return names[name] or name
end

-- One history instance survives picker openings. Resolve the current
-- character when observing or recalling a task, since login can change.
function Assignment.new(db)
    local self = {}

    -- Character changes can occur without a plugin reload. Forget both
    -- confirmed and pending values before looking up another character.
    local function load()
        local ok, key = pcall(characterKey)
        if not ok or not key then
            self.key, self.last, self.pending, self.unreadable = nil, nil, nil, nil
            return false
        end
        if self.key ~= key then
            self.key, self.last, self.pending, self.unreadable = key, nil, nil, nil
            local read, value = pcall(function() return db:GetString(key) end)
            if not read then Log.warn("history.load", "Could not read the previous assignment.") end
            if read and type(value) == "string" then self.last = value end
        end
        return true
    end

    -- Sample on periodic logic ticks while Pick a Task is fully closed.
    -- Opening it, losing the target or switching characters breaks the streak.
    function self:observe(closed)
        if not closed or not load() then self.pending = nil; return end
        local ok, name = pcall(activeTask)
        self.unreadable = not ok
        if not ok then Log.warn("history.read", "Cannot read task data. Previous assignment will retry.") end
        if not ok or not name then self.pending = nil; return end
        -- Require consecutive readings so a partial client update cannot
        -- combine the previous target with a new remaining count.
        if self.pending == name and self.last ~= name then
            self.last = name
            local written, saved = pcall(function() return db:SetString(self.key, name) end)
            if not written or not saved then
                Log.warn("history.save", "Could not save the previous assignment. Available this session only.")
            end
        end
        self.pending = name
    end

    -- The stored name only identifies a candidate. The current list supplies
    -- the row key, so a task from an earlier opening cannot target a new row.
    function self:find(snapshot)
        if not load() then return nil, "Player unavailable" end
        if not self.last then
            return nil, self.unreadable and "Task data unavailable" or "No task recorded yet"
        end
        for _, entry in ipairs(snapshot.entries) do
            if entry.name == self.last then return entry end
        end
        return nil, "Boss not in this list"
    end
    return self
end

return Assignment
