-- Search terms can describe a boss, the encounter or another boss in
-- the same dungeon. Only the portrait map is used to identify portal
-- artwork. Extra search terms must never determine the native action.
local aliases = {
    ["Flesh Hatcher"] = "Flesh-hatcher Mhekarnahz",
    ["Flesh-hatcher Mhekarnahz"] = "Flesh-hatcher Mhekarnahz",
    ["Araxxor"] = "Araxxi",
    ["Araxyte hive"] = "Araxxi",
    ["Barrows"] = "The Barrows Brothers",
    ["Barrows Brothers"] = "The Barrows Brothers",
    ["Barrows: Rise of the Six"] = "The Barrows: Rise of the Six",
    ["Rise of the Six"] = "The Barrows: Rise of the Six",
    ["Fight Caves"] = "TzTok-Jad",
    ["TzHaar Fight Cave"] = "TzTok-Jad",
    ["TzHaar Fight Caves"] = "TzTok-Jad",
    ["Fight Kiln"] = "Har-Aken",
    ["TokHaar Fight Kiln"] = "Har-Aken",
    ["Liberation of Mazcab"] = "Beastmaster Durzag",
    ["Twin Furies"] = "The Twin Furies",
    ["Vindicta"] = "Vindicta & Gorvek",
    ["Telos, the Warden"] = "Telos",
    ["Solak"] = "Solak, Guardian of the Grove",
    ["Temple of Aminishi"] = "Seiryu the Azure Serpent",
    ["The Temple of Aminishi"] = "Seiryu the Azure Serpent",
    ["Dragonkin Laboratory"] = "Black Stone Dragon",
    ["The Dragonkin Laboratory"] = "Black Stone Dragon",
    ["Shadow Reef"] = "The Ambassador",
    ["The Shadow Reef"] = "The Ambassador",
    ["Raksha"] = "Raksha, the Shadow Colossus",
    ["Kerapac"] = "Kerapac, the bound",
    ["TzekHaar Front"] = "TzKal-Zuk",
    ["The Zamorakian Undercity"] = "Zamorak, Lord of Chaos",
    ["Zamorakian Undercity"] = "Zamorak, Lord of Chaos",
    ["Zamorak"] = "Zamorak, Lord of Chaos",
    ["Rasial"] = "Rasial, the First Necromancer",
    ["Rasial's Citadel"] = "Rasial, the First Necromancer",
    ["Vorkath"] = "Zemouregal & Vorkath",
    ["Fort Forinthry"] = "Zemouregal & Vorkath",
    ["Sanctum of Rebirth"] = "Nakatra, Devourer Eternal",
    ["Gate of Elidinis"] = "The Gate of Elidinis",
    ["Amascut"] = "Amascut, the Devourer",
    ["Ivar"] = "Ivar, King of Bones",
    ["Silverquill"] = "Silverquill, the Dreadhog",
    ["Ghrazi Blood Knights"] = "The Ghrazi Blood Knights",
}

-- Match common spellings as well as the names shown by the client.
local terms = {
    ["The Ambassador"] = {"ED3", "Crassian Leviathan", "Taraket"},
    ["Black Stone Dragon"] = {"ED2", "Astellarn", "Verak Lith"},
    ["Seiryu the Azure Serpent"] = {"ED1", "Sanctum Guardian", "Masuta"},
    ["Zamorak, Lord of Chaos"] = {"ED4", "Zammy"},
    ["Nakatra, Devourer Eternal"] = {"Kezalam", "Vermyx"},
    ["Beastmaster Durzag"] = {"Yakamaru", "Mazcab", "Raids"},
    ["Nex, Angel of Death"] = {"AoD"},
    ["The Barrows: Rise of the Six"] = {"RotS"},
    ["King Black Dragon"] = {"KBD"},
    ["Queen Black Dragon"] = {"QBD"},
    ["Kalphite King"] = {"KK"},
    ["Kalphite Queen"] = {"KQ"},
    ["The Gate of Elidinis"] = {"Gate of Elidinis"},
    ["Rex Matriarchs"] = {"Orikalka", "Pthentraken", "Rathis", "Osseous"},
}
for location, boss in pairs(aliases) do
    terms[boss] = terms[boss] or {}
    table.insert(terms[boss], location)
end

local function compact(text)
    return (text:lower():gsub("&","and"):gsub("[^%w]",""))
end

-- Normalise the query once for both views. Keep the literal comparison so
-- punctuation-only searches cannot become an empty match for every entry.
local function matcher(query)
    local plain = (query or ""):lower():match("^%s*(.-)%s*$")
    if plain == "" then return function() return true end end
    local needle = compact(plain)
    local function contains(name)
        return name:lower():find(plain,1,true) or (needle ~= "" and compact(name):find(needle,1,true))
    end
    return function(entry)
        local boss = entry.portrait or aliases[entry.name] or entry.name
        if contains(entry.name) or contains(boss) then return true end
        -- Hermod shares this portal with Rasial, but their Reaper
        -- assignments are separate choices.
        if entry.portrait == "Rasial, the First Necromancer" and contains("Hermod, the Spirit of War") then
            return true
        end
        if boss == "Hermod, the Spirit of War" and needle:find("cit",1,true) and contains("Rasial's Citadel") then
            return true
        end
        if terms[boss] then
            for _, name in ipairs(terms[boss]) do
                if contains(name) then return true end
            end
        end
        return false
    end
end

return {portraits=aliases, matcher=matcher}

