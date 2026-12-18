-- Resolve names through RSprite. Never bypass its blocked-sprite
-- checks with numeric IDs, even when a name is missing on a newer client.
local portraits = require("portraits")
local profiles = require("model_profiles")
local Log = require("diagnostics")
local Icons = {}
-- Match the disabled portal style in Better Teleport UIs 1.1.0.
local LOCKED_BRIGHTNESS = -10000
local LOCKED_ALPHA = 0.4
-- Gregorovic's pale armour stays bright even after the lighting change.
-- Limit the model's exposure only during this locked portrait.
local LOCKED_EXPOSURE = { ["Gregorovic"] = 0.001 }

-- Both pickers reuse resolved artwork data. Native models and sprites
-- stay on the individual tile so closing a window releases its handles.
function Icons.new(library, ids)
    return { library = library, ids = ids, models = {}, cache = {}, resolve = Icons.resolve, paint = Icons.paint }
end

local function lookup(library, portrait)
    local name = portrait[1]
    local sprite = library.Get(name)
    if type(sprite) ~= "number" or sprite <= 0 or sprite > 2147483647 or sprite % 1 ~= 0 then return end
    -- Check the reverse mapping too, in case a symbol became an alias.
    if library.Name(sprite) ~= name then return end
    return { name = name, width = portrait[2], height = portrait[3] }
end

-- Nil means the name has not been checked yet. Cache failed lookups as
-- false so scrolling and filtering do not keep querying a missing sprite.
function Icons:resolve(label)
    local portrait = portraits[label]
    if not self.library or not portrait then return end
    if self.cache[label] == nil then
        local ok, icon = pcall(lookup, self.library, portrait)
        if not ok or not icon then
            -- This is a static catalogue symbol, never a player search or task.
            Log.warn("portrait.lookup", "Background unavailable (" .. portrait[1] .. ").", not ok and icon)
        end
        self.cache[label] = ok and icon or false
    end
    return self.cache[label] or nil
end

-- Arena and NPC resolution are independent. Some destinations only have a
-- model. Keep the original numeric NPC as a fallback for a missing symbol.
local function symbol(ids, group, key)
    if type(key) == "number" then return key end
    local ok, value = pcall(function() return ids[group][key] end)
    if ok and type(value) == "number" and value >= 0 then return value end
end

-- Profiles use a 120-unit camera square. Catalogue-only models keep their
-- 250-unit framing. Reuse the resolved table so unchanged tiles keep animating.
local function modelFor(self, label)
    if not label then return end
    if self.models[label] then return self.models[label] end
    local data, profile = portraits[label], profiles[label]
    local resolved = profile and symbol(self.ids, "NPC", profile[1])
    local npc = resolved or data and data[4]
    if not npc then return end
    local model = {
        npc = npc,
        lockedExposure = LOCKED_EXPOSURE[label],
        sequence = resolved and symbol(self.ids, "Seq", profile[2]) or nil,
        scene = profile and 120 or 250,
        zoom = profile and profile[3] or data[5],
        -- Boss card YOFFSET is in world units. The teleport renderer
        -- measures modelOffset in UI units on its reference square.
        worldY = profile and 0 or data[6],
        screenY = profile and profile[4] or 0,
    }
    self.models[label] = model
    return model
end

-- A gallery slot can cycle through several locked bosses before showing
-- an unlocked one. Scale from the original values on every change so the
-- multiplier never compounds. Only keep numbers from the native component.
local function setSilhouette(slot)
    local normal = slot.normalLighting
    if not slot.masked and not normal then return end

    local model = slot.model
    local env = model.environment
    if not normal then
        normal = {
            ambient = env.ambient, contrast = env.contrast,
            bloomScale = env.bloomScale, alpha = model.alpha,
        }
    end

    local brightness = slot.masked and LOCKED_BRIGHTNESS or 1
    env.ambient = normal.ambient * brightness
    env.contrast = normal.contrast * brightness
    env.bloomScale = normal.bloomScale * brightness
    -- Restore the original limits even when the next boss is also locked.
    local limit = slot.masked and slot.currentModel.lockedExposure
    if limit and normal.maxAutoExposure == nil then
        normal.minAutoExposure, normal.maxAutoExposure = env.minAutoExposure, env.maxAutoExposure
    end
    if normal.maxAutoExposure ~= nil then
        env.minAutoExposure = limit and 0 or normal.minAutoExposure
        env.maxAutoExposure = limit or normal.maxAutoExposure
    end
    -- The environment getter returns a copy. Save the baseline before
    -- writing either property so a failed update can still be reversed.
    slot.normalLighting = normal
    model.environment = env
    model.alpha = slot.masked and LOCKED_ALPHA or normal.alpha
    if not slot.masked then slot.normalLighting = nil end
end

-- Keep the model inside the portrait layer so it scrolls and clips with
-- the card. Apply the idle sequence only when its model identity changes.
local function foreground(api, slot, icon, size)
    if not slot.model then
        slot.model = api.Model.new(slot.picture)
        slot.currentModel, slot.normalLighting = nil, nil
        slot.model.hidden = true
        slot.model.clickthrough = true
    end
    local model = slot.model
    model:SetSize(size, size)
    model:SetPos((slot.artWidth - size) // 2, 0)
    if slot.currentModel ~= icon then
        if slot.currentModel and slot.currentModel.sequence then
            pcall(function() model.animID = -1 end)
        end
        model:SetModel(api.ModelType.NPC_MODEL, icon.npc)
        if icon.sequence then
            local ok = pcall(function() model.animID = icon.sequence end)
            if not ok then Log.warn("portrait.idle", "Idle animation unavailable.") end
        end
        slot.currentModel = icon
    end
    local scene, distance = icon.scene, icon.zoom
    model.viewDistance = distance
    -- Always reset both vectors when a recycled slot changes profile.
    model.worldOffset = Vector3.new(0, icon.worldY, 0)
    model.screenOffset = Vector3.new(0, math.floor(icon.screenY * size / scene), 0)
    -- Some client builds expose fewer writable model properties. If scaling
    -- isn't available, pull the camera back to fit the smaller UI square.
    local scaled = pcall(function() model.modelWidth, model.modelHeight = scene, scene end)
    if not scaled then model.viewDistance = math.floor(distance * scene / size + 0.5) end
    setSilhouette(slot)
    model.hidden = false
end

-- Each slot owns one pair of components. Hide both before recycling it, even
-- if the next result is unknown or a dependency fails during scrolling.
function Icons:paint(api, slot, label, size)
    local ok, drawn = pcall(function()
        if slot.model then slot.model.hidden = true end
        if slot.sprite then slot.sprite.hidden = true end
        if (slot.blocked and not slot.masked) or size <= 0 then return false end
        local model = modelFor(self, label)
        if not model then return false end
        local icon = not slot.masked and self:resolve(label)
        -- Always allocate the background first. Otherwise an arena drawn
        -- on a later row could cover the recycled model.
        if not slot.sprite then
            slot.sprite = api.Sprite.new(slot.picture)
            slot.sprite.clickthrough, slot.sprite.hidden = true, true
        end
        -- A named background can lag behind a game update.
        if not icon then
            local rendered, problem = pcall(foreground, api, slot, model, size)
            if not rendered then
                if slot.model then slot.model.hidden = true end
                Log.warn("portrait.model", "Could not draw a boss portrait.", problem)
            end
            return rendered
        end
        local sprite = slot.sprite
        -- Fill the live tile behind the caption. Centre-crop the arena
        -- within the picture layer, preserving the original aspect ratio.
        local w, h = slot.artWidth, slot.artHeight
        local scale = math.max(w / icon.width, h / icon.height)
        local width = math.max(1, math.floor(icon.width * scale + 0.5))
        local height = math.max(1, math.floor(icon.height * scale + 0.5))
        sprite:SetSize(width, height)
        sprite:SetPos((w - width) // 2, (h - height) // 2)
        local ok, applied = pcall(self.library.SetSource, sprite, icon.name)
        if not ok or not applied then
            sprite.hidden = true
            Log.warn("portrait.sprite", "RSprite could not display a background.")
            foreground(api, slot, model, size)
            return true
        end
        sprite.hidden = false
        local loaded, problem = pcall(foreground, api, slot, model, size)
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
