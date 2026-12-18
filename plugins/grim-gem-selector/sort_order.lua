-- UI entry IDs are local to the dropdown. They never identify game rows.
local Sort = {}
local labels = {
    "Chronological (Old -> New)",
    "Chronological (New -> Old)",
    "Alphabetical (Ascending)",
    "Alphabetical (Descending)",
}

-- Boss introductions in release order. Native Reaper slots start with
-- Araxxi and are not a timeline. Equal releases are ordered by name.
-- Keep unknown additions selectable at the end until a rank is known.
local releases = {
    {"King Black Dragon"}, {"Kalphite Queen"}, {"The Barrows Brothers"},
    {"TzTok-Jad"}, {"Dagannoth Kings"}, {"Chaos Elemental"}, {"Giant Mole"},
    {"Commander Zilyana", "General Graardor", "Kree'arra", "K'ril Tsutsaroth"},
    {"Bork"}, {"Corporeal Beast"}, {"Tormented demons"}, {"Nex"}, {"Glacor cavern"},
    {"Har-Aken"}, {"Queen Black Dragon"}, {"Kalphite King"}, {"Legiones"}, {"Vorago"},
    {"The Barrows: Rise of the Six"}, {"Airut peninsula"}, {"Araxxi"}, {"Beastmaster Durzag"},
    {"Gregorovic", "Helwyr", "The Twin Furies", "Vindicta & Gorvek"},
    {"Telos"}, {"Nex, Angel of Death"}, {"The Magister"}, {"Solak, Guardian of the Grove"},
    {"Seiryu the Azure Serpent"}, {"Black Stone Dragon"}, {"The Ambassador"},
    {"Raksha, the Shadow Colossus"}, {"Rex Matriarchs"}, {"Kerapac, the bound"},
    {"Arch-Glacor"}, {"Croesus"}, {"TzKal-Zuk"}, {"Zamorak, Lord of Chaos"},
    {"Hermod, the Spirit of War", "Rasial, the First Necromancer"},
    {"Zemouregal & Vorkath"}, {"Nakatra, Devourer Eternal"}, {"The Gate of Elidinis"},
    {"Amascut, the Devourer"}, {"Flesh-hatcher Mhekarnahz"}, {"Ivar, King of Bones"},
    {"Silverquill, the Dreadhog"}, {"The Ghrazi Blood Knights"},
}
local rank = {}
for i, group in ipairs(releases) do
    for _, name in ipairs(group) do rank[name] = i end
end

-- Nil hands a tie back to the alphabetical comparison. A known release
-- always sorts ahead of an unknown one, even when the order is reversed.
function Sort.earlier(a,b,descending)
    local x,y = rank[a.portrait or a.name], rank[b.portrait or b.name]
    if x == y then return nil end
    if not x or not y then return x ~= nil end
    if descending then return x > y end
    return x < y
end

-- Return the one-based label index. Each order has two directions, with
-- descending second. Only the dropdown uses zero-based client IDs.
function Sort.current(options)
    return (options.chronological and 1 or 3) + (options.descending and 1 or 0)
end

-- Change the two persisted flags as one edit so both views refresh once.
function Sort.change(options, choice)
    if not labels[choice] or choice == Sort.current(options) then return false end
    options.chronological, options.descending = choice <= 2, choice % 2 == 0
    options.dirty, options.revision = true, options.revision + 1
    return true
end

-- Create entries in display order with explicit, stable IDs. Selection
-- callbacks queue a request, never move a control during native dispatch.
function Sort.dropdown(api, ids, parent, options, request)
    local node = api.List.new(parent)
    node.stylesheetID = ids.StyleSheet.DROPDOWN_DEFAULT
    node.dropdownMaxVisibleEntries = #labels
    node.enabled, node.clickthrough = true, false
    -- Match the client's zero-based dropdown positions as well as its
    -- entry IDs. Internally the preference indices are Lua's 1..4.
    for i, label in ipairs(labels) do node:Add(label, i-1) end
    local selected = Sort.current(options)
    local applied = node:SetEntrySelected(selected-1, true, false)
    node:Subscribe(api.Hook.ONSELECTIONCHANGED, "grim-gem-order", function(_, entryID, active)
        if (active == 1 or active == true) and type(entryID) == "number" and labels[entryID+1] then
            selected = entryID+1
            request(selected)
        end
    end)
    local function sync()
        local choice = Sort.current(options)
        if selected == choice then return end
        selected = choice
        applied = node:SetEntrySelected(choice-1, true, false)
    end
    -- Some client updates change the displayed choice without delivering a
    -- selected event. Read back the unique selected ID on a normal refresh.
    -- Never let an old dropdown override a preference changed in another view.
    local canRead = true
    local function selectedChoice()
        local choice
        for i=1,#labels do
            local active = node:GetEntrySelected(i-1)
            if active == true or active == 1 then
                if choice then return end
                choice = i
            end
        end
        return choice
    end
    local function poll()
        if not canRead or applied == false or selected ~= Sort.current(options) then return end
        local ok, choice = pcall(selectedChoice)
        if not ok then canRead = false; return end
        if choice and choice ~= selected then
            selected = choice
            request(choice)
        end
    end
    return node, sync, poll
end

return Sort
