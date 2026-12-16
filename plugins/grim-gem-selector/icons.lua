-- Resolve names through RSprite. Never bypass its blocked-sprite
-- checks with numeric IDs, even when a name is missing on a newer client.
local portraits = require("portraits")
local Log = require("diagnostics")
local Icons = {}

function Icons.new(library)
    return { library = library, cache = {}, resolve = Icons.resolve, paint = Icons.paint }
end

local function lookup(library, portrait)
    local name = portrait[1]
    local sprite = library.Get(name)
    if type(sprite) ~= "number" or sprite <= 0 or sprite > 2147483647 or sprite % 1 ~= 0 then return end
    -- Check the reverse mapping too, in case a symbol became an alias.
    if library.Name(sprite) ~= name then return end
    return { name = name, id = sprite, width = portrait[2], height = portrait[3],
        npc = portrait[4], zoom = portrait[5], offset = portrait[6] }
end

-- Nil means the name has not been checked yet. Cache failed lookups as
-- false so paging and filtering do not keep querying a missing sprite.
function Icons:resolve(label)
    local portrait = portraits[label]
    if not self.library or not portrait then return end
    if self.cache[label] == nil then
        local ok, icon = pcall(lookup, self.library, portrait)
        if not ok or not icon then
            Log.warn("portrait.lookup", "A sprite is unavailable. Showing the name only.", not ok and icon)
        end
        self.cache[label] = ok and icon or false
    end
    return self.cache[label] or nil
end

-- RSprite supplies the arena. The boss in front is a separate 3D component.
-- Scale the camera from the boss card's reference size to the slot, keeping
-- the per-boss viewing distance and vertical translation in scene units.
local function foreground(api, slot, icon, size)
    if not slot.model then
        slot.model = api.Model.new(slot.picture or slot.layer)
        slot.model.hidden = true
        slot.model.clickthrough = true
    end
    local model = slot.model
    model:SetSize(size, size)
    model:SetPos(0, 0)
    model:SetModel(api.ModelType.NPC_MODEL, icon.npc)
    model.viewDistance = icon.zoom
    model.worldOffset = Vector3.new(0, icon.offset, 0)
    -- Some client builds expose fewer writable model properties. If scaling
    -- isn't available, pull the camera back to fit the smaller UI square.
    local scaled = pcall(function() model.modelWidth, model.modelHeight = 250, 250 end)
    if not scaled then model.viewDistance = math.floor(icon.zoom * 250 / size + 0.5) end
    model.hidden = false
end

-- Each slot owns one pair of components. Hide both before recycling it, even
-- if the next result is unknown or a dependency fails while changing pages.
function Icons:paint(api, slot, label, size)
    local ok, drawn = pcall(function()
        if slot.model then slot.model.hidden = true end
        if slot.sprite then slot.sprite.hidden = true end
        local icon = label and self:resolve(label)
        if not icon or size <= 0 then return false end
        if not slot.sprite then
            slot.sprite = api.Sprite.new(slot.picture or slot.layer)
            slot.sprite.clickthrough = true
        end
        local sprite = slot.sprite
        local scale = size / math.max(icon.width, icon.height)
        local width = math.max(1, math.floor(icon.width * scale + 0.5))
        local height = math.max(1, math.floor(icon.height * scale + 0.5))
        sprite:SetSize(width, height)
        sprite:SetPos((size - width) // 2, (size - height) // 2)
        if not self.library.SetSource(sprite, icon.name) then
            sprite.hidden = true
            Log.warn("portrait.sprite", "RSprite could not display a background. Showing the name only.")
            return false
        end
        sprite.hidden = false
        local loaded, problem = pcall(foreground, api, slot, icon, size)
        if not loaded then
            if slot.model then pcall(function() slot.model:Destroy() end) end
            slot.model = nil
            Log.warn("portrait.model", "Could not draw a model. Showing the background only.", problem)
        end
        return true
    end)
    if ok then return drawn end
    if slot.model then pcall(function() slot.model:Destroy() end) end
    if slot.sprite then pcall(function() slot.sprite:Destroy() end) end
    slot.sprite, slot.model = nil, nil
    Log.error("portrait.draw", "Portrait failed. Showing the name only.", drawn)
    return false
end

return Icons
