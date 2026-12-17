-- Store portal filters and ordering separately from task preferences.
local Log = require("diagnostics")
local PortalOptions = {}
local key = "portalOptions.v1"

function PortalOptions.new(db)
    local self = {hideAttuned=false, hideLocked=false, revision=0}
    local ok, data = pcall(function() return db:GetStructuredData(key) end)
    if ok and type(data) == "table" then
        self.hideAttuned = data.hideAttuned == true
        self.hideLocked = data.hideLocked == true
        self.descending, self.chronological = data.descending == true, data.chronological == true
    elseif not ok then
        Log.warn("portal.load", "Could not read portal filters. Using defaults.")
    end

    -- The picker checks this revision for edits from either panel. A sender-only
    -- checkbox event toggles the previous value.
    function self:change(field, value)
        if value == nil then value = not self[field] end
        if self[field] == value then return end
        self[field], self.dirty = value, true
        self.revision = self.revision + 1
    end

    -- Save all pending changes together on Logic or shutdown, outside input dispatch.
    function self:flush()
        if not self.dirty then return end
        self.dirty = false
        local success, written = pcall(function()
            return db:SetStructuredData(key, {
                hideAttuned=self.hideAttuned, hideLocked=self.hideLocked,
                descending=self.descending, chronological=self.chronological,
            })
        end)
        if not success or not written then
            Log.warn("portal.save", "Could not save portal options. Changes apply this session.")
        end
    end
    return self
end

-- An attuned destination is unavailable for a different reason from a
-- locked destination. Keep it visible when only Hide Locked is ticked.
function PortalOptions.filter(entries, options, locks)
    if not options.hideAttuned and not options.hideLocked then return entries end
    local visible = {}
    for _, entry in ipairs(entries) do
        local reason = entry.blocked or locks[entry.key]
        local attuned = reason == "Already attuned"
        if not reason or (attuned and not options.hideAttuned) or (not attuned and not options.hideLocked) then
            visible[#visible+1] = entry
        end
    end
    return visible
end

return PortalOptions
