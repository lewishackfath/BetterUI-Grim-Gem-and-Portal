-- Grim Gem preferences survive a window rebuild and are independent of
-- assignment history. Save only display options and original boss names.
local Log = require("diagnostics")
local TaskOptions = {}
local key = "taskOptions.v1"

-- Load only known flags and bounded names. Keep saved names outside the
-- current catalogue so Manage can still unhide an older or renamed boss.
function TaskOptions.new(db)
    local self = {hidden = {}, descending = false, hideLocked = false, dropThe = false, revision = 0}
    local ok, saved = pcall(function() return db:GetStructuredData(key) end)
    if not ok then
        Log.warn("tasks.load", "Could not read task filters. Using defaults.")
    elseif type(saved) == "table" then
        self.descending = saved.descending == true
        self.chronological = saved.chronological == true
        self.hideLocked = saved.hideLocked == true
        self.dropThe = saved.dropThe == true
        if type(saved.hidden) == "table" then
            for name, hidden in pairs(saved.hidden) do
                if hidden == true and type(name) == "string" and #name <= 120 and not name:find("%c") then
                    self.hidden[name] = true
                end
            end
        end
    end

    -- A checked boss is visible. Store only unchecked names so new bosses
    -- appear by default. Sort.change updates both ordering flags separately.
    -- Bump the shared revision once per edit so other open views can refresh.
    function self:change(command, entry, value)
        if command == "visibility" and entry then
            if value == nil then value = self.hidden[entry.name] == true end
            if value == (not self.hidden[entry.name]) then return false end
            if value then
                self.hidden[entry.name] = nil
            else
                self.hidden[entry.name] = true
            end
        elseif command == "restore" then
            self.hidden = {}
        elseif command == "hideLocked" or command == "dropThe" then
            if value == nil then value = not self[command] end
            if self[command] == value then return false end
            self[command] = value
        else
            return false
        end
        self.dirty, self.revision = true, self.revision + 1
        return true
    end

    -- Never write to PersistentDB inside an input callback. Multiple
    -- changes in a tick are saved together by the plugin's logic handler.
    function self:flush()
        if not self.dirty then return end
        self.dirty = false
        local success, written = pcall(function()
            return db:SetStructuredData(key, {
                descending = self.descending, chronological = self.chronological, hideLocked = self.hideLocked,
                dropThe = self.dropThe, hidden = self.hidden,
            })
        end)
        if not success or not written then
            Log.warn("tasks.save", "Could not save task filters. Changes apply this session.")
        end
    end
    return self
end

return TaskOptions
