-- Standalone Lua 5.1 / 5.3+ Offline Verification Suite for RXPBestQuest
-- Loads every addon file in .toc order against mocked WoW / RXP / Questie APIs.

local unpackFn = table.unpack or unpack

--------------------------------------------------------------------------------
-- Minimal WoW & Library Mocks
--------------------------------------------------------------------------------
_G.bit = _G.bit or {
    band = function(a, b)
        local res, bitval = 0, 1
        while a > 0 and b > 0 do
            if a % 2 == 1 and b % 2 == 1 then res = res + bitval end
            bitval = bitval * 2
            a = math.floor(a / 2)
            b = math.floor(b / 2)
        end
        return res
    end,
}

local playerLevel = 25
local completedQuests = {}
local activeQuests = {}
local completeObjectives = {}
local activeQuestLogCount = 8
local partySubgroupMembers = 0
local bagItemCounts = {}
local registeredEvents = {}
local lastSetStepArg = nil
local selectedAbandonQuestId = nil

local mockTime = 1000
_G.GetTime = function() return mockTime end
_G.UnitLevel = function() return playerLevel end
_G.UnitXPMax = function() return 28000 end
_G.UnitFactionGroup = function() return "Alliance" end
_G.UnitClass = function() return "Warrior", "WARRIOR", 1 end
_G.InCombatLockdown = function() return false end
_G.IsInRaid = function() return false end
_G.IsInGroup = function() return partySubgroupMembers > 0 end
_G.GetNumSubgroupMembers = function() return partySubgroupMembers end

_G.C_QuestLog = {
    IsQuestFlaggedCompleted = function(id) return completedQuests[id] == true end,
    IsOnQuest = function(id) return activeQuests[id] == true end,
    IsComplete = function(id) return completeObjectives[id] == true end,
    GetNumQuestLogEntries = function()
        local ids = {}
        for qid, on in pairs(activeQuests) do
            if on then ids[#ids + 1] = qid end
        end
        if #ids > 0 then
            return #ids, #ids
        end
        return activeQuestLogCount + 3, activeQuestLogCount
    end,
    GetInfo = function(idx)
        local ids = {}
        for qid, on in pairs(activeQuests) do
            if on then ids[#ids + 1] = qid end
        end
        table.sort(ids)
        local qid = ids[idx]
        if qid then
            return { questID = qid, isHeader = false, isHidden = false }
        end
        return nil
    end,
    GetMaxNumQuestsCanAccept = function() return 20 end,
    IsUnitOnQuest = function() return false end,
    SetSelectedQuest = function(qid) selectedAbandonQuestId = qid end,
    SetAbandonQuest = function() end,
    AbandonQuest = function()
        if selectedAbandonQuestId then
            activeQuests[selectedAbandonQuestId] = nil
            completeObjectives[selectedAbandonQuestId] = nil
            selectedAbandonQuestId = nil
        end
    end,
}

_G.C_Timer = {
    After = function(delay, fn) mockTime = mockTime + delay + 0.001 fn() end,
    NewTicker = function(_, _) return { Cancel = function() end } end,
}

-- Mock Quest Database
-- Coordinates: Zone 1426 (Dun Morogh): wx = x * 20, wy = y * 20, instance = 0
-- Zone 1414 (Kalimdor): wx = x * 20, wy = y * 20, instance = 1
local MOCK_NPCS = {
    [101] = { name = "Captain Belgrum", friendly = true, spawns = { [1] = { { 10, 10 } } } },   -- (200, 200, inst 0)
    [102] = { name = "Frostmane Scout", friendly = false, spawns = { [1] = { { 25, 10 } } } },  -- (500, 200, inst 0)
    [103] = { name = "Mountaineer Thalos", friendly = true, spawns = { [1] = { { 50, 10 } } } },-- (1000, 200, inst 0)
    [104] = { name = "Town Crier", friendly = true, spawns = { [1] = { { 10.5, 10 } } } },      -- (210, 200, inst 0) ~10 yds from (200,200)
    [105] = { name = "Distant Messenger", friendly = true, spawns = { [1] = { { 40, 40 } } } }, -- (800, 800, inst 0) far breadcrumb
    [106] = { name = "Kalimdor Hermit", friendly = true, spawns = { [2] = { { 20, 20 } } } },   -- Cross-continent (inst 1)
    [107] = { name = "Next-Chapter Ranger", friendly = true, spawns = { [1] = { { 26, 10 } } } },-- (520, 200, inst 0) right along route!
    [108] = { name = "Far Peaks Dwarf", friendly = true, spawns = { [1] = { { 99, 62 } } } },    -- (1980, 1240, inst 0) ~2050 yd round-trip detour
    [109] = { name = "Mid-Flight Hermit", friendly = true, spawns = { [1] = { { 150, 10 } } } }, -- (3000, 200, inst 0) sits directly between (200,200) and (6000,200)!
    [110] = { name = "Departure Innkeeper", friendly = true, spawns = { [1] = { { 11, 10 } } } },-- (220, 200, inst 0) right at departure hub before .hs!
    [111] = { name = "Loch Modan Mountaineer", friendly = true, spawns = { [3] = { { 30, 10 } } } }, -- Zone 1432 (different zone, inst 0)
    [112] = { name = "Elite Yeti", friendly = false, spawns = { [1] = { { 25, 10 } } } },
}

local MOCK_ITEMS = {
    [9001] = { name = "Sword of the Ancients", quality = 3, itemLevel = 34, class = 2, questRewards = { 3005 } },
    [9002] = { name = "Signet of the Thane", quality = 3, itemLevel = 32, class = 4, questRewards = { 6003 } },
    [9010] = { name = "Westfall Deed", quality = 2, itemLevel = 15, class = 12, npcDrops = { 102 } },
    [9011] = { name = "OOX-17 Distress Beacon", quality = 2, itemLevel = 40, class = 12, npcDrops = { 102, 102, 102, 102, 102, 102, 102, 102, 102, 102, 102, 102 } },
}

_G.C_Item = {
    GetItemInfo = function(itemId)
        local it = MOCK_ITEMS[itemId]
        if not it then return nil end
        return it.name, "|cff0070dd|Hitem:" .. itemId .. "|h[" .. it.name .. "]|h|r", it.quality, it.itemLevel, 20, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 135349, 1000, it.class
    end,
    GetItemCount = function(itemId)
        return bagItemCounts[itemId] or 0
    end,
}

local MOCK_QUESTS = {
    -- Chain: 1001 (Town -> Camp -> Town) -> unlocks 1002 (at Mountaineer Thalos)
    [1001] = {
        name = "Scout the Ridge",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 101 } },
        objectives = { { { 102, "Frostmane Scout slain", 6 } } },
        finishedBy = { { 101 } },
        xp = 1850,
    },
    [1002] = {
        name = "Assault the Hold",
        requiredLevel = 22,
        questLevel = 26,
        preQuestSingle = { 1001 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        breadcrumbs = { 1003, 1004 },
        xp = 2400,
    },
    -- Close breadcrumb (10 yds from step 1!)
    [1003] = {
        name = "Report to Thalos",
        requiredLevel = 20,
        questLevel = 25,
        breadcrumbForQuestId = 1002,
        startedBy = { { 104 } },
        finishedBy = { { 103 } },
        xp = 450,
    },
    -- Far breadcrumb (~850 yds away)
    [1004] = {
        name = "Distant Summons",
        requiredLevel = 20,
        questLevel = 25,
        breadcrumbForQuestId = 1002,
        startedBy = { { 105 } },
        finishedBy = { { 103 } },
        xp = 450,
    },
    -- Optional cross-guide turn-in (already near Town/Camp!)
    [2001] = {
        name = "Nip 'Em in the Bud",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 101 } },
        objectives = { { { 102, "Relic Recovered", 1 } } },
        finishedBy = { { 103 } },
        xp = 1950,
    },
    -- Cross-continent prerequisite leading to a MAJOR 3-step chain + Rare Sword + Dungeon!
    -- Should NOT be silently skipped -> must emit RECOMMENDED_SKIP alert!
    [3001] = {
        name = "Across the Sea",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 106 } },
        finishedBy = { { 106 } },
        xp = 1800,
    },
    [3002] = {
        name = "Kalimdor Followup",
        requiredLevel = 20,
        questLevel = 25,
        preQuestGroup = { 3001 },
        nextQuestInChain = 3003,
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 1800,
    },
    [3003] = {
        name = "The Sunken Reliquary",
        requiredLevel = 22,
        questLevel = 27,
        preQuestSingle = { 3002 },
        nextQuestInChain = 3004,
        xp = 2400,
    },
    [3004] = {
        name = "Echoes of the Ancients",
        requiredLevel = 24,
        questLevel = 29,
        preQuestSingle = { 3003 },
        nextQuestInChain = 3005,
        xp = 2900,
    },
    [3005] = {
        name = "Blade of the Deep",
        requiredLevel = 26,
        questLevel = 30,
        preQuestSingle = { 3004 },
        isDungeon = true,
        xp = 3800,
    },
    -- Trivial cross-continent prerequisite (NO follow-ups, low XP -> should stay quietly SKIPPED, no alert!)
    [3098] = {
        name = "Trivial Errand Overseas",
        requiredLevel = 20,
        questLevel = 22,
        startedBy = { { 106 } },
        finishedBy = { { 106 } },
        xp = 600,
    },
    [3099] = {
        name = "Minor Overseas Delivery",
        requiredLevel = 20,
        questLevel = 22,
        preQuestSingle = { 3098 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 700,
    },
    -- Moderately far (~2050 yd > 1800 yd default cap) chain that ends in a Rare Ring + Dungeon quest -> should be RESCUED & INJECTED!
    [6001] = {
        name = "Outpost in the Peaks",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 108 } },
        finishedBy = { { 108 } },
        xp = 1900,
    },
    [6002] = {
        name = "The Thane's Trail",
        requiredLevel = 20,
        questLevel = 26,
        preQuestSingle = { 6001 },
        nextQuestInChain = 6003,
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 2200,
    },
    [6003] = {
        name = "The Thane's Signet",
        requiredLevel = 24,
        questLevel = 28,
        preQuestSingle = { 6002 },
        isDungeon = true,
        xp = 3400,
    },
    -- Already covered inside the guide (should NOT be duplicated!)
    [4001] = {
        name = "In-Guide Part 1",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 101 } },
        finishedBy = { { 101 } },
        xp = 1500,
    },
    [4002] = {
        name = "In-Guide Part 2",
        requiredLevel = 20,
        questLevel = 25,
        preQuestSingle = { 4001 },
        startedBy = { { 101 } },
        finishedBy = { { 101 } },
        xp = 1800,
    },
    -- Lookahead next-chapter prerequisite right on current route!
    [5001] = {
        name = "Wetlands Supplies",
        requiredLevel = 20,
        questLevel = 26,
        startedBy = { { 107 } },
        finishedBy = { { 107 } },
        xp = 2100,
    },
    [5002] = {
        name = "March into Wetlands",
        requiredLevel = 20,
        questLevel = 26,
        preQuestSingle = { 5001 },
        startedBy = { { 107 } },
        finishedBy = { { 107 } },
        xp = 2500,
    },
    -- Dungeon Prep test quests (The Deadmines = areaId 1581)
    [7001] = {
        name = "Westfall Messenger",
        requiredLevel = 14,
        questLevel = 18,
        startedBy = { { 101 } },
        finishedBy = { { 101 } },
        xp = 1450,
    },
    [7002] = {
        name = "The Defias Brotherhood",
        requiredLevel = 18,
        questLevel = 22,
        zoneOrSort = 1581,
        isDungeon = true,
        preQuestSingle = { 7001 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 2600,
    },
    -- Teleport-edge trap quest (sits directly on the midpoint of a 5800-yd Hearthstone jump!)
    [8001] = {
        name = "Mid-Flight Mirage",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 109 } },
        finishedBy = { { 109 } },
        xp = 1800,
    },
    [8002] = {
        name = "Stormwind Report",
        requiredLevel = 20,
        questLevel = 25,
        preQuestSingle = { 8001 },
        startedBy = { { 109 } },
        finishedBy = { { 109 } },
        xp = 1900,
    },
    -- Pre-Hearth quick errand right at departure hub (11,10)
    [8003] = {
        name = "Innkeeper's Parcel",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { { 110 } },
        finishedBy = { { 110 } },
        xp = 1850,
    },
    [8004] = {
        name = "Parcel Receipt",
        requiredLevel = 20,
        questLevel = 25,
        preQuestSingle = { 8003 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 1900,
    },
    -- Outdoor Elite prerequisite quest (skipped solo, allowed in party!)
    [8501] = {
        name = "Slay the Wendigo King",
        requiredLevel = 20,
        questLevel = 26,
        isElite = true,
        startedBy = { { 101 } },
        objectives = { { { 112, "Wendigo King slain", 1 } } },
        finishedBy = { { 101 } },
        xp = 2300,
    },
    [8502] = {
        name = "Trophy of the King",
        requiredLevel = 20,
        questLevel = 26,
        preQuestSingle = { 8501 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 2400,
    },
    -- Bag-item starter vs World-drop RNG starter quests
    [8601] = {
        name = "Furlbrow's Deed",
        requiredLevel = 14,
        questLevel = 22,
        startedBy = { nil, nil, { 9010 } },
        finishedBy = { { 103 } },
        xp = 1900,
    },
    [8602] = {
        name = "Find OOX-17/TN!",
        requiredLevel = 20,
        questLevel = 25,
        startedBy = { nil, nil, { 9011 } },
        finishedBy = { { 103 } },
        xp = 2100,
    },
    [8603] = {
        name = "Rescue OOX-17/TN!",
        requiredLevel = 20,
        questLevel = 25,
        preQuestSingle = { 8602 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 2500,
    },
    -- Multi-part Warrior Class Power-Spike Chain (zoneOrSort = -81 = WARRIOR!)
    [9101] = {
        name = "A Warrior's Training",
        requiredLevel = 23,
        questLevel = 24,
        zoneOrSort = -81,
        requiredClasses = 1,
        nextQuestInChain = 9102,
        startedBy = { { 108 } },
        objectives = { { { 102, "Sparring Dummy tested", 1 } } },
        finishedBy = { { 108 } },
        xp = 1950,
    },
    [9102] = {
        name = "Bartleby's Mug",
        requiredLevel = 23,
        questLevel = 25,
        zoneOrSort = -81,
        requiredClasses = 1,
        preQuestSingle = { 9101 },
        startedBy = { { 108 } },
        finishedBy = { { 108 } },
        xp = 2350,
    },
}

-- Mock RXP Addon
local mockRxp = {
    player = { level = 25, maxlevel = 60, faction = "Alliance" },
    guides = {},
    pickUpList = {},
    turnInList = {},
    functions = {},
    settings = { ReplaceColors = function(el) return el end },
    IsQuestTurnedIn = function(id) return completedQuests[id] == true end,
    IsOnQuest = function(id) return activeQuests[id] == true end,
    IsQuestComplete = function(id) return completeObjectives[id] == true end,
    GetGuideProgress = function() return 1, nil end,
    SetStep = function(n, n2)
        if type(n) == "table" then n = n2 end
        lastSetStepArg = n
    end,
}

function mockRxp.ParseLine(line, step)
    step.elements = step.elements or {}
    if line:sub(1, 1) == "*" then
        table.insert(step.elements, { text = line:sub(2), textOnly = true, hideTooltip = true, step = step })
    elseif line:sub(1, 2) == ">>" then
        table.insert(step.elements, { text = line:sub(3), textOnly = true, step = step })
    elseif line:match("^%.goto%s+") then
        local mapId, x, y = line:match("^%.goto%s+(%d+),([%d%.]+),([%d%.]+)")
        mapId, x, y = tonumber(mapId), tonumber(x), tonumber(y)
        local inst = (mapId == 1414) and 1 or 0
        table.insert(step.elements, {
            tag = "goto",
            zone = mapId,
            x = x,
            y = y,
            wx = x * 20,
            wy = y * 20,
            instance = inst,
            textOnly = true,
            step = step,
        })
    elseif line:match("^%.accept%s+") then
        local qid, txt = line:match("^%.accept%s+(%d+)%s*>>%s*(.*)")
        table.insert(step.elements, { tag = "accept", questId = tonumber(qid), text = txt, step = step })
    elseif line:match("^%.complete%s+") then
        local qid, obj = line:match("^%.complete%s+(%d+),(%d+)")
        table.insert(step.elements, { tag = "complete", questId = tonumber(qid), obj = tonumber(obj), text = "Obj", step = step })
    elseif line:match("^%.turnin%s+") then
        local qid, txt = line:match("^%.turnin%s+(%-?%d+)%s*>>%s*(.*)")
        qid = tonumber(qid)
        table.insert(step.elements, {
            tag = "turnin",
            questId = math.abs(qid),
            skipIfMissing = (qid < 0) or nil,
            text = txt,
            step = step,
        })
    elseif line:match("^%.target%s+") then
        table.insert(step.elements, { tag = "target", textOnly = true, step = step })
    elseif line:match("^%.mob%s+") then
        table.insert(step.elements, { tag = "mob", textOnly = true, step = step })
    elseif line:match("^%.hs%s*") then
        table.insert(step.elements, { tag = "hs", text = "Hearth", step = step })
    elseif line:match("^%.fly%s*") then
        table.insert(step.elements, { tag = "fly", text = "Fly", step = step })
    elseif line:match("^%.fp%s*") then
        table.insert(step.elements, { tag = "fp", text = "Get Flight Path", step = step })
    elseif line:match("^%.home%s*") then
        table.insert(step.elements, { tag = "home", text = "Set Hearthstone", step = step })
    elseif line:match("^%.use%s+") then
        local iid = line:match("^%.use%s+(%d+)")
        table.insert(step.elements, { tag = "use", itemId = tonumber(iid), textOnly = true, step = step })
    elseif line:match("^%.abandon%s+") then
        local qid, txt = line:match("^%.abandon%s+(%d+)%s*>>%s*(.*)")
        table.insert(step.elements, { tag = "abandon", ids = { tonumber(qid) }, text = txt, step = step })
    elseif line:match("^%.next%s+") then
        local nxt = line:match("^%.next%s+(.+)")
        table.insert(step.elements, { tag = "next", next = nxt, textOnly = true, step = step })
    end
end

function mockRxp.ProcessGuideTable(guide)
    local copy = {
        key = guide.key,
        name = guide.name,
        displayname = guide.displayname or guide.name,
        group = guide.group,
        next = guide.next,
        steps = {},
    }
    for i, s in ipairs(guide.steps) do
        local sc = { stepId = s.stepId or (1000 + i), completewith = s.completewith, optional = s.optional, elements = {} }
        for _, el in ipairs(s.elements) do
            local ec = {}
            for k, v in pairs(el) do ec[k] = v end
            ec.step = sc
            table.insert(sc.elements, ec)
        end
        table.insert(copy.steps, sc)
    end
    return copy
end

function mockRxp:FetchGuide(grp, name)
    return self.guides[(grp or "") .. "||" .. (name or "")]
end

function mockRxp:ReloadGuide()
    if self.currentGuideSource then
        self.currentGuide = mockRxp.ProcessGuideTable(self.currentGuideSource)
    end
end

-- Mock Questie & LibStub
local throwQuestieError = false
_G.Questie = { started = true, db = { char = { complete = completedQuests } } }
_G.QuestieLoader = {
    ImportModule = function(_, modName)
        if modName == "QuestieDB" then
            local qPointers, iPointers = {}, {}
            for k in pairs(MOCK_QUESTS) do qPointers[k] = true end
            for k in pairs(MOCK_ITEMS) do iPointers[k] = true end
            return {
                QuestPointers = qPointers,
                ItemPointers = iPointers,
                QueryQuestSingle = function(qid, field)
                    if throwQuestieError then error("Simulated upstream Questie API change!") end
                    local q = MOCK_QUESTS[qid]
                    return q and q[field] or nil
                end,
                QueryItemSingle = function(iid, field)
                    local it = MOCK_ITEMS[iid]
                    return it and it[field] or nil
                end,
                IsDungeonQuest = function(qid)
                    return MOCK_QUESTS[qid] and MOCK_QUESTS[qid].isDungeon or false
                end,
                IsEliteQuest = function(qid)
                    return MOCK_QUESTS[qid] and MOCK_QUESTS[qid].isElite or false
                end,
                GetNPC = function(_, npcId) return MOCK_NPCS[npcId] end,
                GetObject = function() return nil end,
                GetItem = function(_, iid) return MOCK_ITEMS[iid] end,
            }
        elseif modName == "ZoneDB" then
            return {
                GetUiMapIdByAreaId = function(_, areaId)
                    if areaId == 1 then return 1426 end
                    if areaId == 2 then return 1414 end
                    if areaId == 3 then return 1432 end
                    return nil
                end,
                IsDungeonZone = function(areaId)
                    return areaId == 1581
                end,
                GetParentZoneId = function(_, areaId)
                    return areaId
                end,
                GetLocalizedDungeonName = function(_, areaId)
                    if areaId == 1581 then return "The Deadmines" end
                    return nil
                end,
            }
        elseif modName == "QuestXP" then
            return {
                GetQuestLogRewardXP = function(_, qid)
                    return MOCK_QUESTS[qid] and MOCK_QUESTS[qid].xp or 0
                end,
            }
        end
        return nil
    end,
}

local HBDMock = {
    GetWorldCoordinatesFromZone = function(_, xNorm, yNorm, uiMapId)
        local inst = (uiMapId == 1414) and 1 or 0
        return (xNorm * 100) * 20, (yNorm * 100) * 20, inst
    end,
}

_G.LibStub = setmetatable({
    libs = {
        ["HereBeDragons-2.0"] = HBDMock,
        ["AceAddon-3.0"] = {
            NewAddon = function(_, tbl, name)
                tbl.name = name
                tbl.RegisterEvent = function(_, ev, fn) registeredEvents[ev] = fn end
                tbl.RegisterChatCommand = function() end
                tbl.Print = function() end
                return tbl
            end,
            GetAddon = function(_, name)
                if name == "RXPGuides" then return mockRxp end
            end,
        },
    },
}, {
    __call = function(self, libName)
        return self.libs[libName]
    end,
})

--------------------------------------------------------------------------------
-- Load Addon Files in Exact .toc Order
--------------------------------------------------------------------------------
local addonFiles = {
    "Core.lua",
    "Reliability.lua",
    "Settings.lua",
    "GuideStepIndex.lua",
    "PayoffAnalyzer.lua",
    "ChainResolver.lua",
    "DungeonPrep.lua",
    "ExcursionManager.lua",
    "ChapterBridge.lua",
    "WorthEvaluator.lua",
    "RoutePlanner.lua",
    "StepSynthesizer.lua",
    "Injector.lua",
    "UI.lua",
}

local sharedNs = {}
for _, file in ipairs(addonFiles) do
    local chunk, err = loadfile(file)
    assert(chunk, "Failed to load " .. file .. ": " .. tostring(err))
    chunk("GuideWeaver", sharedNs)
end

local BQ = _G.GuideWeaver
BQ:OnInitialize()
BQ:OnEnable()

--------------------------------------------------------------------------------
-- Helper to Build Test Steps
--------------------------------------------------------------------------------
local function MakeStep(stepId, lines, props)
    local st = { stepId = stepId, elements = {} }
    if props then
        for k, v in pairs(props) do st[k] = v end
    end
    for _, l in ipairs(lines) do
        mockRxp.ParseLine(l, st)
    end
    return st
end

--------------------------------------------------------------------------------
-- Test Cases
--------------------------------------------------------------------------------
local passed = 0
local function RunTest(name, fn)
    fn()
    passed = passed + 1
    print(string.format("[PASS] %d. %s", passed, name))
end

-- Build Next-Chapter Guide for Lookahead
mockRxp.guides["Forever||02. Wetlands"] = {
    key = "Forever||02. Wetlands",
    group = "Forever",
    name = "02. Wetlands",
    steps = {
        MakeStep(2001, { ".goto 1426,26,10", ".accept 5002 >> Accept March into Wetlands" }),
    },
}

-- Build Active Guide:
-- Step 1: Town Hub (10,10) -> (200,200) + accepts 4001
-- Step 2: #completewith next sticky step at (25,10) -> (500,200) (Mob Camp!)
-- Step 3: Target of #completewith next at (25,10) -> (500,200) + turns in 4001 & accepts 4002
-- Step 4: Return to Town Hub (10,10) -> (200,200)
-- Step 5: Travel to Mountaineer Thalos (50,10) -> (1000,200) -> .accept 1002 (missing prereq 1001!) + #optional .turnin 2001 + .accept 3002 (cross-continent prereq!)
local testGuide = {
    key = "Forever||01. Dun Morogh",
    group = "Forever",
    name = "01. Dun Morogh",
    next = "Forever\\02. Wetlands",
    steps = {
        MakeStep(101, { ".goto 1426,10,10", ".accept 4001 >> Accept In-Guide Part 1" }),
        MakeStep(102, { ".goto 1426,25,10", ">>Kill wolves along the way" }, { completewith = "next" }),
        MakeStep(103, { ".goto 1426,25,10", ".turnin 4001 >> Turn in In-Guide Part 1", ".accept 4002 >> Accept In-Guide Part 2" }),
        MakeStep(104, { ".goto 1426,10,10", ">>Restock in town" }),
        MakeStep(105, {
            ".goto 1426,50,10",
            ".accept 1002 >> Accept Assault the Hold",
            ".turnin -2001 >> Turn in Nip 'Em in the Bud",
            ".accept 3002 >> Accept Kalimdor Followup",
            ".accept 3099 >> Accept Minor Overseas Delivery",
            ".accept 6002 >> Accept The Thane's Trail",
        }),
    },
}
mockRxp.currentGuideSource = testGuide

local result = mockRxp.ProcessGuideTable(testGuide)

RunTest("Does NOT duplicate in-guide chain 4001 -> 4002", function()
    for _, cand in ipairs(BQ.lastReport.candidates) do
        assert(cand.targetQuestId ~= 4001 and cand.targetQuestId ~= 4002, "4001/4002 was already covered in guide!")
    end
end)

RunTest("Flags cross-continent high-payoff chain 3002 as RECOMMENDED_SKIP with inline alert, while keeping trivial 3099 quietly SKIPPED", function()
    local major, trivial
    for _, cand in ipairs(BQ.lastReport.candidates) do
        if cand.targetQuestId == 3002 then major = cand end
        if cand.targetQuestId == 3099 then trivial = cand end
    end
    assert(major and major.decision == "RECOMMENDED_SKIP" and not major.inject, "Expected 3002 to be RECOMMENDED_SKIP")
    assert(major.payoff and major.payoff.followUpCount == 3, "Expected 3 follow-up quests traced for 3002")
    assert(major.payoff.hasDungeonFinale, "Expected Dungeon finale detected on 3005")
    assert(#major.payoff.notableRewards == 1 and major.payoff.notableRewards[1].itemId == 9001, "Expected Rare Sword 9001 detected on 3005")
    assert(BQ.lastReport.importantSkipCount == 1, "Expected importantSkipCount == 1")

    -- Verify inline step alert was attached to Step 105!
    local hasInlineAlert = false
    for _, st in ipairs(result.steps) do
        if st.stepId == 105 then
            for _, el in ipairs(st.elements) do
                if el.rxpbqAlert and el.text:find("Sword of the Ancients") then
                    hasInlineAlert = true
                end
            end
        end
    end
    assert(hasInlineAlert, "Expected inline step warning mentioning Sword of the Ancients on Step 105")

    assert(trivial and trivial.decision == "SKIPPED" and not trivial.isImportantSkip, "Trivial quest 3099 must stay quietly SKIPPED")
end)

RunTest("Rescues & auto-injects moderately far (~2050 yd > 1800 yd cap) chain 6001 -> 6002 because finale 6003 has Rare Ring + Dungeon", function()
    local rescued = nil
    for _, cand in ipairs(BQ.lastReport.candidates) do
        if cand.targetQuestId == 6002 then rescued = cand end
    end
    assert(rescued and rescued.inject and rescued.decision == "INJECT",
        "Expected 6001 -> 6002 to be rescued by Rare Ring + Dungeon finale payoff, got " .. tostring(rescued and rescued.decision))
end)

RunTest("Weaves 1001 (accept -> complete -> turnin) across Town -> Camp -> Town with ~0 yd detour and causal order", function()
    local posAccept, posComplete, posTurnin, posTarget1002
    for idx, st in ipairs(result.steps) do
        if BQ.StepContainsQuest(st, 1001) then
            local stg = (st.rxpbq.stagesByQuest and st.rxpbq.stagesByQuest[1001]) or st.rxpbq.stage
            if stg == "accept" then posAccept = idx end
            if stg == "complete" then posComplete = idx end
            if stg == "turnin" then posTurnin = idx end
        end
        if st.stepId == 105 then posTarget1002 = idx end
    end
    assert(posAccept and posComplete and posTurnin and posTarget1002, "Missing woven 1001 stages")
    assert(posAccept < posComplete and posComplete < posTurnin and posTurnin < posTarget1002,
        string.format("Invalid causal order: accept=%d complete=%d turnin=%d target=%d", posAccept, posComplete, posTurnin, posTarget1002))

    -- Check near-zero detour for 1001!
    for _, cand in ipairs(BQ.lastReport.candidates) do
        if cand.targetQuestId == 1002 then
            assert(cand.detourYards < 5, "Expected 0 yd detour for hub-piggybacked chain 1001, got " .. tostring(cand.detourYards))
        end
    end
end)

RunTest("Never inserts a step between `#completewith next` (stepId 102) and its successor (stepId 103)", function()
    local idx102, idx103
    for idx, st in ipairs(result.steps) do
        if st.stepId == 102 then idx102 = idx end
        if st.stepId == 103 then idx103 = idx end
    end
    assert(idx102 and idx103 and idx103 == idx102 + 1,
        string.format("#completewith next pair was split! 102 at %s, 103 at %s", tostring(idx102), tostring(idx103)))
end)

RunTest("Injects nearby breadcrumb 1003 (<= 150 yd) while ignoring far breadcrumb 1004", function()
    local has1003, has1004 = false, false
    for _, st in ipairs(result.steps) do
        if BQ.StepContainsQuest(st, 1003) then has1003 = true end
        if BQ.StepContainsQuest(st, 1004) then has1004 = true end
    end
    assert(has1003, "Expected close breadcrumb 1003 to be injected")
    assert(not has1004, "Expected far breadcrumb 1004 not to be injected")
end)

RunTest("Recovers worthwhile optional cross-guide turn-in 2001 and respects toggle", function()
    local has2001 = false
    for _, st in ipairs(result.steps) do
        if BQ.StepContainsQuest(st, 2001) then has2001 = true end
    end
    assert(has2001, "Expected optional cross-guide quest 2001 pickup/complete to be injected")

    BQ.db.profile.includeOptionalTurnIns = false
    local resDisabled = mockRxp.ProcessGuideTable(testGuide)
    local hasWhenDisabled = false
    for _, st in ipairs(resDisabled.steps) do
        if BQ.StepContainsQuest(st, 2001) then hasWhenDisabled = true end
    end
    assert(not hasWhenDisabled, "Expected 2001 NOT to be injected when includeOptionalTurnIns = false")
    BQ.db.profile.includeOptionalTurnIns = true
end)

RunTest("Lookahead (#next) injects nearby prerequisite 5001 for next guide chapter", function()
    local has5001 = false
    for _, st in ipairs(result.steps) do
        if BQ.StepContainsQuest(st, 5001) then has5001 = true end
    end
    assert(has5001, "Expected lookahead prerequisite 5001 to be injected along route")
end)

RunTest("Prompt Mode holds chains until approved, and Force/Ignore overrides work", function()
    BQ.db.profile.injectionMode = "prompt"
    local promptRes = mockRxp.ProcessGuideTable(testGuide)
    mockRxp.currentGuide = promptRes
    assert(#promptRes.steps == #testGuide.steps, "Prompt mode should hold unapproved injections")
    assert(BQ.lastReport.pendingCount > 0, "Expected pending prompt candidates")

    BQ:ApproveAllPromptCandidates()
    assert(#mockRxp.currentGuide.steps > #testGuide.steps, "Expected approved chains to inject on reload")

    -- Test Ignore override on 1002
    BQ:SetQuestOverride(1002, "ignore")
    for _, st in ipairs(mockRxp.currentGuide.steps) do
        assert(not BQ.StepContainsQuest(st, 1001), "Ignored quest 1002 prereq 1001 should not be injected")
    end
    BQ:SetQuestOverride(1002, nil)
    BQ.db.profile.injectionMode = "auto"
end)

RunTest("Deterministic stepId stays identical across reloads", function()
    local r1 = mockRxp.ProcessGuideTable(testGuide)
    local r2 = mockRxp.ProcessGuideTable(testGuide)
    assert(#r1.steps == #r2.steps, "Step counts must match across reloads")
    for i = 1, #r1.steps do
        assert(r1[i] == nil and r1.steps[i].stepId == r2.steps[i].stepId, "stepId mismatch at index " .. i)
    end
end)

RunTest("Fault isolation gracefully returns untouched guide if upstream Questie throws an error", function()
    BQ.Adapter:InvalidateCache()
    throwQuestieError = true
    local safeRes = mockRxp.ProcessGuideTable(testGuide)
    throwQuestieError = false
    assert(safeRes and #safeRes.steps == #testGuide.steps, "Fault isolation must preserve original guide steps")
end)

RunTest("GuideStepIndex isolates target quest from multi-quest hub steps without leaking unrelated quests", function()
    local hubGuide = {
        key = "Forever||00. Intro Hub",
        group = "Forever",
        name = "00. Intro Hub",
        steps = {
            MakeStep(50, {
                ".goto 1426,10,10",
                ">>Talk to Captain Belgrum",
                ".accept 1001 >> Accept Scout the Ridge",
                ".accept 9999 >> Accept Unrelated Quest",
            }),
        },
    }
    BQ.GuideStepIndex:IndexSingleGuide(hubGuide)
    local stages = BQ.GuideStepIndex:GetAuthoredStages(1001, "Forever")
    assert(stages and stages.accept, "Expected authored accept stage for 1001")
    for _, el in ipairs(stages.accept.elements) do
        assert(el.questId ~= 9999, "Unrelated quest 9999 leaked into extracted step!")
    end
end)

RunTest("Mid-guide jump (starting at Step 3 after skipping Step 1) recovers missed in-guide .accept 4001", function()
    BQ.Adapter:InvalidateCache()
    mockRxp.GetGuideProgress = function() return 3, 103 end -- Jumped directly to stepId 103!
    local midRes = mockRxp.ProcessGuideTable(testGuide)
    mockRxp.GetGuideProgress = function() return 1, nil end

    local recovered4001 = false
    for _, st in ipairs(midRes.steps) do
        if BQ.StepContainsQuest(st, 4001) then
            local stg = (st.rxpbq.stagesByQuest and st.rxpbq.stagesByQuest[4001]) or st.rxpbq.stage
            if stg == "accept" then recovered4001 = true end
        end
    end
    assert(recovered4001, "Expected mid-guide jump to recover missed .accept 4001 before .turnin 4001")
end)

RunTest("DismissAlert suppresses RECOMMENDED_SKIP alert for a user-acknowledged quest", function()
    BQ:DismissAlert(3002)
    local afterDismiss = mockRxp.ProcessGuideTable(testGuide)
    assert(afterDismiss and BQ.lastReport.importantSkipCount == 0, "Expected importantSkipCount == 0 after DismissAlert")
    BQ:HandleSlashCommand("reset")
end)

RunTest("Woven steps retain their badge and attach contextual help to the actual quest action", function()
    local checkedWoven = false
    for _, st in ipairs(result.steps) do
        if BQ.StepContainsQuest(st, 1001) then
            assert(st.title and (st.title:find("Woven Step") or st.title:find("Woven Hub Step")), "Expected Woven Step title badge on injected step")
            local foundVisibleNote = false
            for _, el in ipairs(st.elements) do
                if el.rxpbqHelp and el.questId and el.tag then
                    foundVisibleNote = true
                end
            end
            assert(foundVisibleNote, "Expected contextual help attached to the actual quest action")
            checkedWoven = true
        end
    end
    assert(checkedWoven, "Expected to inspect woven 1001 step")
end)

RunTest("Teleport / Hearthstone Edge Guard rejects midpoint quests under `.hs` line while allowing pre-hearth hub quests", function()
    local hsGuide = {
        key = "Forever||HS Test",
        group = "Forever",
        name = "HS Test",
        steps = {
            MakeStep(301, { ".goto 1426,10,10", ">>Finish up at Kharanos" }),
            MakeStep(302, { ".hs >> Hearth to Stormwind" }),
            MakeStep(303, {
                ".goto 1426,300,10",
                ".accept 8002 >> Accept Stormwind Report",
                ".accept 8004 >> Accept Parcel Receipt",
            }),
        },
    }
    local hsRes = mockRxp.ProcessGuideTable(hsGuide)
    local candMid, candHub
    for _, c in ipairs(BQ.lastReport.candidates) do
        if c.targetQuestId == 8002 then candMid = c end
        if c.targetQuestId == 8004 then candHub = c end
    end
    assert(candMid and not candMid.inject and candMid.detourYards > 2500,
        "Mid-flight quest 8001 under .hs line must NOT get fake 0-yd detour! Got detour=" .. tostring(candMid and candMid.detourYards))
    assert(candHub and candHub.inject and candHub.detourYards <= 50,
        "Pre-hearth departure hub quest 8003 should be woven cleanly before .hs! Got detour=" .. tostring(candHub and candHub.detourYards))
    assert(#hsRes.steps > #hsGuide.steps, "Expected pre-hearth quest steps injected")
end)

RunTest("Cross-Zone Terrain Wall Penalty adds ridge/border cost across different uiMapId zones", function()
    local pZoneA = { wx = 400, wy = 200, instance = 0, uiMapId = 1426 }
    local pSameZone = { wx = 600, wy = 200, instance = 0, uiMapId = 1426 }
    local pOtherZone = { wx = 600, wy = 200, instance = 0, uiMapId = 1432 }
    local dSame = BQ.Adapter:TravelDistance(pZoneA, pSameZone)
    local dCross = BQ.Adapter:TravelDistance(pZoneA, pOtherZone)
    assert(math.abs(dSame - 200) < 1, "Same-zone distance should be 200 yds")
    assert(dCross > 600, "Cross-zone 200-yd Euclidean shortcut must incur terrain wall penalty, got " .. tostring(dCross))
end)

RunTest("Quest Log Capacity Guard prevents weaving held chains when Quest Log is at 19/20", function()
    activeQuestLogCount = 19
    local fullRes = mockRxp.ProcessGuideTable(testGuide)
    activeQuestLogCount = 8
    assert(#fullRes.steps == #testGuide.steps, "At 19/20 quests (with 1 reserve), auto-weaving must hold off so main guide never overflows")
    local sawBlocked = false
    for _, c in ipairs(BQ.lastReport.candidates) do
        if c.questLogBlocked and c.reason:find("Quest Log near cap") then
            sawBlocked = true
        end
    end
    assert(sawBlocked, "Expected candidate flagged with Quest Log near cap")
end)

RunTest("Party Sync Awareness skips outdoor Elite solo but weaves automatically when in a party of 2+", function()
    local eliteGuide = {
        key = "Forever||Elite Test",
        group = "Forever",
        name = "Elite Test",
        steps = {
            MakeStep(401, { ".goto 1426,10,10", ">>Start in Kharanos" }),
            MakeStep(402, { ".goto 1426,25,10", ">>Pass Yeti Cave" }),
            MakeStep(403, { ".goto 1426,10,10", ">>Back to Kharanos" }),
            MakeStep(404, { ".goto 1426,50,10", ".accept 8502 >> Accept Trophy of the King" }),
        },
    }
    BQ.Adapter:InvalidateCache()
    partySubgroupMembers = 0
    local soloRes = mockRxp.ProcessGuideTable(eliteGuide)
    assert(#soloRes.steps == #eliteGuide.steps, "Outdoor Elite prerequisite 8501 should be skipped when solo")

    partySubgroupMembers = 1 -- Party of 2!
    local partyRes = mockRxp.ProcessGuideTable(eliteGuide)
    partySubgroupMembers = 0
    assert(#partyRes.steps > #eliteGuide.steps, "Outdoor Elite prerequisite 8501 should weave automatically in a party of 2+")
end)

RunTest("1-Click Stock Preview toggles cleanly between 100% stock RXP steps and woven steps", function()
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(testGuide)
    local wovenCount = #mockRxp.currentGuide.steps
    assert(wovenCount > #testGuide.steps, "Expected woven steps active before Stock Preview")

    BQ:ToggleStockPreview(true)
    assert(#mockRxp.currentGuide.steps == #testGuide.steps, "Stock Preview must restore 100% unmodified RXP steps")
    assert((BQ.lastReport.previewHeldCount or 0) > 0, "Expected previewHeldCount > 0 in Stock Preview")

    BQ:ToggleStockPreview(false)
    assert(#mockRxp.currentGuide.steps == wovenCount, "Disabling Stock Preview must seamlessly restore woven steps")
end)

RunTest("DungeonPrep discovers Deadmines (1581), detects missing outdoor pre-chain 7001 -> 7002, and auto-weaves when queued", function()
    BQ.DungeonPrep:ResetCache()
    local dungeons = BQ.DungeonPrep:GetDungeons()
    assert(#dungeons >= 1 and dungeons[1].id == 1581, "Expected The Deadmines (1581) in DungeonPrep catalog")

    local eval = BQ.DungeonPrep:EvaluateDungeon(1581)
    assert(eval and eval.needsChainCount == 1, "Expected 1 dungeon quest needing outdoor pre-chain (7002)")
    assert(eval.entries[1].prereqIds[1] == 7001, "Expected missing outdoor prereq 7001 identified")

    local queued = BQ.DungeonPrep:QueueAllMissingForDungeon(1581)
    assert(queued == 1 and BQ.DungeonPrep:GetTotalQueuedCount() == 1, "Expected 7002 queued for Dungeon Prep")

    local prepRes = mockRxp.ProcessGuideTable(testGuide)
    local wove7001 = false
    for _, st in ipairs(prepRes.steps) do
        if BQ.StepContainsQuest(st, 7001) then
            wove7001 = true
        end
    end
    assert(wove7001, "Expected queued Deadmines pre-quest 7001 to weave automatically when passing Kharanos")
    BQ.DungeonPrep:ClearQueueForDungeon(1581)
end)

RunTest("Minimal UI corner tab, pop-out side drawer (Guide & Dungeons tabs), and Quick Menu render cleanly without AceGUI", function()
    local function NewMockFrame()
        local f = { shown = true, width = 100, height = 280, scripts = {} }
        function f:SetSize(w, h) self.width, self.height = w, h end
        function f:SetWidth(w) self.width = w end
        function f:SetHeight(h) self.height = h end
        function f:GetHeight() return self.height end
        function f:GetRight() return 400 end
        function f:SetFrameStrata() end
        function f:SetFrameLevel() end
        function f:RegisterForClicks() end
        function f:SetBackdrop() end
        function f:SetBackdropColor() end
        function f:SetBackdropBorderColor() end
        function f:SetPoint() end
        function f:ClearAllPoints() end
        function f:SetParent() end
        function f:SetAlpha() end
        function f:EnableMouse() end
        function f:SetClampedToScreen() end
        function f:SetScrollChild() end
        function f:Show() self.shown = true end
        function f:Hide() self.shown = false end
        function f:IsShown() return self.shown end
        function f:SetScript(ev, fn) self.scripts[ev] = fn end
        function f:CreateTexture()
            local t = { shown = true }
            function t:SetColorTexture() end
            function t:SetHeight() end
            function t:SetSize() end
            function t:SetRotation() end
            function t:SetPoint() end
            function t:SetTexture(p) self.texturePath = p end
            function t:SetTexCoord() end
            function t:Show() self.shown = true end
            function t:Hide() self.shown = false end
            return t
        end
        function f:CreateFontString()
            local fs = { txt = "", shown = true }
            function fs:SetPoint() end
            function fs:ClearAllPoints() end
            function fs:SetWidth() end
            function fs:SetJustifyH() end
            function fs:SetWordWrap() end
            function fs:SetText(s) self.txt = tostring(s or "") end
            function fs:GetStringWidth() return #self.txt * 5 end
            function fs:Show() self.shown = true end
            function fs:Hide() self.shown = false end
            function fs:IsShown() return self.shown end
            return fs
        end
        return f
    end

    _G.UIParent = NewMockFrame()
    _G.UISpecialFrames = {}
    _G.GetScreenWidth = function() return 1920 end
    _G.BackdropTemplateMixin = true
    _G.CreateFrame = function() return NewMockFrame() end
    mockRxp.RXPFrame = NewMockFrame()

    BQ:InitializeUI()
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(testGuide)
    BQ:RefreshUI()
    assert(BQ.badgeFrame and BQ.badgeFrame:IsShown(), "Expected minimal corner tab shown on RXP window")

    BQ:ToggleInspector(true, "guide")
    assert(BQ.drawerFrame and BQ.drawerFrame:IsShown(), "Expected slim pop-out side drawer shown on Guide tab")
    assert(#BQ.drawerFrame.rows > 0, "Expected candidate rows rendered in Guide drawer")

    BQ:ToggleInspector(true, "dungeons")
    assert(BQ.activeDrawerTab == "dungeons", "Expected drawer switched to Dungeons tab")

    BQ:ShowQuickMenu(BQ.badgeFrame)
    assert(BQ.quickMenu and BQ.quickMenu:IsShown(), "Expected right-click Quick Menu shown")
end)

RunTest("Same-Hub Step Merging consolidates co-located woven pickups into one Woven Hub Step", function()
    BQ.db.profile.mergeHubSteps = true
    local mergedRes = mockRxp.ProcessGuideTable(testGuide)
    BQ.db.profile.mergeHubSteps = false
    local unmergedRes = mockRxp.ProcessGuideTable(testGuide)
    BQ.db.profile.mergeHubSteps = true

    assert(#mergedRes.steps < #unmergedRes.steps,
        string.format("Expected merged step count (%d) < unmerged (%d)", #mergedRes.steps, #unmergedRes.steps))

    local foundMergedCard = false
    for _, st in ipairs(mergedRes.steps) do
        if st.rxpbq and st.rxpbq.mergedQuestIds and #st.rxpbq.mergedQuestIds >= 2 then
            foundMergedCard = true
            assert(st.title and st.title:find("Woven Hub Step"), "Expected Woven Hub Step title")
        end
    end
    assert(foundMergedCard, "Expected at least one consolidated Woven Hub Step")
end)

RunTest("`.fp` / `.home` Tie-Breaker places town-hub woven errands AFTER grabbing Flight Path", function()
    local fpGuide = {
        key = "Forever||FP Test",
        group = "Forever",
        name = "FP Test",
        steps = {
            MakeStep(501, { ".goto 1426,10,10", ".fp >> Get Kharanos Flight Path" }),
            MakeStep(502, { ".goto 1426,10,10", ">>Visit Innkeeper" }),
            MakeStep(503, { ".goto 1426,50,10", ".accept 8004 >> Accept Parcel Receipt" }),
        },
    }
    local fpRes = mockRxp.ProcessGuideTable(fpGuide)
    local fpIdx, wovenIdx
    for idx, st in ipairs(fpRes.steps) do
        if st.stepId == 501 then fpIdx = idx end
        if BQ.StepContainsQuest(st, 8003) then wovenIdx = idx end
    end
    assert(fpIdx and wovenIdx and wovenIdx > fpIdx,
        string.format("Expected woven hub errand (%s) placed AFTER .fp step (%s)", tostring(wovenIdx), tostring(fpIdx)))
end)

RunTest("Bag Item Check weaves owned quest-starter item as 0-yd `.use`, while RNG Drop Guard skips unowned world-drops", function()
    local dropGuide = {
        key = "Forever||Drop Test",
        group = "Forever",
        name = "Drop Test",
        steps = {
            MakeStep(601, { ".goto 1426,50,10", ".turnin -8601 >> Turn in Furlbrow's Deed", ".accept 8603 >> Accept Rescue OOX-17/TN!" }),
        },
    }
    -- Put Westfall Deed (9010) in bags, leave OOX beacon (9011) NOT in bags!
    bagItemCounts[9010] = 1
    bagItemCounts[9011] = 0
    BQ.Adapter:InvalidateCache()

    local dropRes = mockRxp.ProcessGuideTable(dropGuide)
    bagItemCounts[9010] = nil

    local usedBagDeed = false
    local woveRngBeacon = false
    for _, st in ipairs(dropRes.steps) do
        if BQ.StepContainsQuest(st, 8601) then
            for _, el in ipairs(st.elements) do
                if el.tag == "use" and el.itemId == 9010 then usedBagDeed = true end
            end
        end
        if BQ.StepContainsQuest(st, 8602) then woveRngBeacon = true end
    end
    assert(usedBagDeed, "Expected owned Westfall Deed in bags to synthesize instant .use 9010 step")
    assert(not woveRngBeacon, "Expected unowned 12-mob RNG world-drop starter 8602 to be skipped")
end)

RunTest("Class Quest detection flags Warrior class quest (-81) and boosts priority", function()
    assert(BQ.Adapter:IsPlayerClassQuest(9101), "Expected 9101 (zoneOrSort -81) detected as Warrior Class Quest")
    assert(not BQ.Adapter:IsPlayerClassQuest(1001), "Regular quest 1001 must not be flagged as Class Quest")
end)

RunTest("Power-Spike Excursion (`Go Now ↩`) chains multi-part Class Quest + Optimal Return step and cancels cleanly", function()
    if BQ.drawerFrame then BQ.drawerFrame:Hide() end
    BQ:HandleSlashCommand("reset")
    BQ.ExcursionManager:ResetCache()

    -- Simulate being mid-guide at Step 3 (stepId 103) when Class Quest 9101 -> 9102 is unlocked!
    mockRxp.currentGuideSource = testGuide
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(testGuide)
    mockRxp.GetGuideProgress = function() return 3, 103 end

    assert(BQ.ExcursionManager.pendingMilestone and BQ.ExcursionManager.pendingMilestone.rootQuestId == 9101,
        "Expected Warrior Class Chain 9101 -> 9102 detected as pending milestone")
    assert(BQ.milestonePopup and BQ.milestonePopup:IsShown(), "Expected compact Milestone Popup shown beside RXP")

    -- Click `Go Now ↩`!
    lastSetStepArg = nil
    local started = BQ.ExcursionManager:StartExcursion(9101)
    assert(started, "Expected StartExcursion(9101) to succeed")

    local saw9101, saw9102, sawReturn, anchorPos, returnPos
    for idx, st in ipairs(mockRxp.currentGuide.steps) do
        if st.rxpbqExcursion and st.rxpbq then
            if st.rxpbq.stage == "return" then
                sawReturn = idx
                returnPos = idx
            elseif st.rxpbq.questId == 9101 then
                saw9101 = saw9101 or idx
            elseif st.rxpbq.questId == 9102 then
                saw9102 = saw9102 or idx
            end
        end
        if st.stepId == 103 then anchorPos = idx end
    end

    assert(saw9101 and saw9102 and sawReturn, "Expected full multi-part Class Chain (9101 -> 9102) + Optimal Return step")
    assert(saw9101 < saw9102 and saw9102 < returnPos and returnPos < anchorPos,
        "Expected Excursion + Return step placed immediately before paused guide step 103")
    assert(lastSetStepArg ~= nil, "Expected RXP SetStep jumped to Excursion start")

    -- Cancel Excursion -> snaps right back to stepId 103!
    lastSetStepArg = nil
    BQ.ExcursionManager:CancelExcursion()
    mockRxp.GetGuideProgress = function() return 1, nil end
    assert(BQ.ExcursionManager:GetActiveExcursion() == nil, "Expected activeExcursion cleared")
    assert(mockRxp.currentGuide.steps[lastSetStepArg].stepId == 103, "Expected RXP SetStep restored directly onto anchor stepId 103")
end)

RunTest("Minor quest events update cached status and zoning triggers the full route update", function()
    mockRxp.currentGuideSource = testGuide
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(testGuide)

    local reloadCount = 0
    local origReload = mockRxp.ReloadGuide
    mockRxp.ReloadGuide = function(selfRxp, ...)
        reloadCount = reloadCount + 1
        return origReload(selfRxp, ...)
    end

    assert(registeredEvents["QUEST_ACCEPTED"], "Expected QUEST_ACCEPTED listener registered")
    local priorReport = BQ.lastReport
    registeredEvents["QUEST_ACCEPTED"]("QUEST_ACCEPTED", 1, 99999)
    assert(BQ.lastReport == priorReport and BQ.routeScanPending, "Small events must keep the cached plan")
    assert(reloadCount == 0, "Quest changes must not rebuild the guide window")

    activeQuests[1001] = true
    registeredEvents["QUEST_ACCEPTED"]("QUEST_ACCEPTED", 1, 1001)
    assert(reloadCount == 0, "Tracked quest changes must also remain light")
    registeredEvents["ZONE_CHANGED_NEW_AREA"]()
    assert(reloadCount == 1 and not BQ.routeScanPending, "Zoning must apply the pending route in one reload")
    activeQuests[1001] = nil

    mockRxp.ReloadGuide = origReload
end)

RunTest("Skyborne Level 10 Druid (`94006 -> 94638`, 64-bit race mask) triggers Excursion prompt even when guide schedules it steps later, and rejects Night Elf `5921`", function()
    -- Simulate Alliance Skyborne Druid at Level 10!
    local prevLevel = playerLevel
    local prevUnitClass = _G.UnitClass
    playerLevel = 10
    _G.UnitClass = function() return "Druid", "DRUID", 11 end

    -- Skyborne Alliance flag = 2^32 = 4294967296
    local skyborneFlag = 4294967296
    local skyborneFlagX2 = skyborneFlag * 2
    BQ.Adapter.QuestiePlayer = {
        HasRequiredRace = function(reqRaces)
            return (not reqRaces) or (reqRaces == 0) or ((reqRaces % skyborneFlagX2) >= skyborneFlag)
        end,
        HasRequiredClass = function(reqClasses)
            local druidFlag = 1024 -- 2^10
            return (not reqClasses) or (reqClasses == 0) or ((reqClasses % (druidFlag * 2)) >= druidFlag)
        end,
    }

    -- Night Elf only Moonglade (requiredRaces = 8) vs Skyborne Bear Form (requiredRaces = 12884901888)
    MOCK_QUESTS[5921] = {
        name = "Moonglade",
        requiredLevel = 10,
        questLevel = 10,
        requiredRaces = 8,
        requiredClasses = 1024,
        zoneOrSort = -263,
        startedBy = { { 101 } },
        finishedBy = { { 101 } },
        xp = 420,
    }
    MOCK_QUESTS[94006] = {
        name = "The Great Ursera Spirit",
        requiredLevel = 10,
        questLevel = 10,
        requiredRaces = 12884901888,
        requiredClasses = 1024,
        zoneOrSort = -263,
        nextQuestInChain = 94638,
        startedBy = { { 103 } },
        finishedBy = { { 108 } },
        xp = 850,
    }
    MOCK_QUESTS[94638] = {
        name = "Strength and Mercy",
        requiredLevel = 10,
        questLevel = 10,
        requiredRaces = 12884901888,
        requiredClasses = 1024,
        zoneOrSort = -263,
        preQuestSingle = { 94006 },
        startedBy = { { 108 } },
        objectives = { { { 102, "Ur'endra slain", 1 } } },
        finishedBy = { { 108 } },
        xp = 1250,
    }
    BQ.Adapter.QuestieDB.QuestPointers[5921] = true
    BQ.Adapter.QuestieDB.QuestPointers[94006] = true
    BQ.Adapter.QuestieDB.QuestPointers[94638] = true

    BQ:HandleSlashCommand("reset")
    BQ.Adapter:InvalidateCache()
    if BQ.drawerFrame then BQ.drawerFrame:Hide() end

    -- Skyborne guide where player is at Step 1 grinding bandits, and `.accept 94006` is way later at Step 8!
    local skyborneGuide = {
        key = "Forever||09-13 Zephras Isle",
        group = "RestedXP Forever Dungeon Guide (A)",
        name = "09-13 Zephras Isle",
        steps = {
            MakeStep(701, { ".goto 1426,10,10", ">>Kill Bandits" }),
            MakeStep(702, { ".goto 1426,12,10", ">>More Bandits" }),
            MakeStep(703, { ".goto 1426,15,10", ">>Escort Aamelia" }),
            MakeStep(704, { ".goto 1426,18,10", ">>Deliver the News" }),
            MakeStep(705, { ".goto 1426,20,10", ">>Vendor in Valanaar" }),
            MakeStep(706, { ".goto 1426,22,10", ">>Equip Greatstaff" }),
            MakeStep(707, { ".goto 1426,25,10", ">>Buy Milk" }),
            MakeStep(708, { ".goto 1426,50,10", ".accept 94006 >> Accept The Great Ursera Spirit" }),
        },
    }
    mockRxp.currentGuideSource = skyborneGuide
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(skyborneGuide)

    assert(not BQ.Adapter:IsPlayerClassQuest(5921), "Night Elf quest 5921 must be rejected for Skyborne Druid")
    assert(BQ.Adapter:IsPlayerClassQuest(94006), "Skyborne Druid quest 94006 must match")

    local ms = BQ.ExcursionManager.pendingMilestone
    assert(ms and ms.rootQuestId == 94006 and ms.chainCount == 2,
        "Expected Skyborne Bear Form chain 94006 -> 94638 prompted even though guide has it 7 steps later!")

    -- Restore globals
    playerLevel = prevLevel
    _G.UnitClass = prevUnitClass
    BQ.Adapter.QuestiePlayer = nil
    MOCK_QUESTS[5921], MOCK_QUESTS[94006], MOCK_QUESTS[94638] = nil, nil, nil
    BQ.Adapter.QuestieDB.QuestPointers[5921] = nil
    BQ.Adapter.QuestieDB.QuestPointers[94006] = nil
    BQ.Adapter.QuestieDB.QuestPointers[94638] = nil
    BQ.Adapter:InvalidateCache()
end)

RunTest("ChapterBridge detects Lv28 outleveling `25-27` guide, skips `27-28` to recommend `28-30`, and separates Safe-to-Abandon filler from Must-Finish turn-ins/FPs/pre-reqs", function()
    local prevLvl = playerLevel
    playerLevel = 28

    -- Quests for Chapter Bridge test:
    -- 9501 = Incomplete standalone Lv24 filler in Quest Log -> Safe to Abandon!
    -- 9502 = 100%-complete quest in Quest Log -> Must-Finish Ready Turn-In!
    -- 9503 = Unstarted prerequisite in 25-27 needed by 9504 in 28-30 -> Must-Finish Pre-Req!
    MOCK_QUESTS[9501] = {
        name = "Wetlands Crocolisk Skins",
        requiredLevel = 20,
        questLevel = 24,
        startedBy = { { 101 } },
        objectives = { { { 102, "Crocolisk Skin", 8 } } },
        finishedBy = { { 101 } },
        xp = 1350,
    }
    MOCK_QUESTS[9502] = {
        name = "Report to Menethil",
        requiredLevel = 22,
        questLevel = 25,
        startedBy = { { 101 } },
        finishedBy = { { 101 } },
        xp = 1650,
    }
    MOCK_QUESTS[9503] = {
        name = "The Missing Diplomat Pt 1",
        requiredLevel = 24,
        questLevel = 27,
        startedBy = { { 101 } },
        finishedBy = { { 103 } },
        xp = 1950,
    }
    MOCK_QUESTS[9504] = {
        name = "The Missing Diplomat Pt 2",
        requiredLevel = 26,
        questLevel = 29,
        preQuestSingle = { 9503 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 2450,
    }
    for _, qid in ipairs({ 9501, 9502, 9503, 9504 }) do
        BQ.Adapter.QuestieDB.QuestPointers[qid] = true
    end

    activeQuests[9501] = true
    activeQuests[9502] = true
    completeObjectives[9502] = true

    mockRxp.guides["Forever||27-28 Redridge"] = {
        key = "Forever||27-28 Redridge",
        group = "Forever",
        name = "27-28 Redridge",
        next = "Forever\\28-30 Duskwood",
        steps = {
            MakeStep(810, { ".goto 1426,15,10", ">>Redridge filler" }),
        },
    }
    mockRxp.guides["Forever||28-30 Duskwood"] = {
        key = "Forever||28-30 Duskwood",
        group = "Forever",
        name = "28-30 Duskwood",
        steps = {
            MakeStep(820, { ".goto 1426,50,10", ".accept 9504 >> Accept The Missing Diplomat Pt 2" }),
        },
    }

    local outleveledGuide = {
        key = "Forever||25-27 Wetlands",
        group = "Forever",
        name = "25-27 Wetlands",
        next = "Forever\\27-28 Redridge",
        steps = {
            MakeStep(801, { ".goto 1426,10,10", ">>Grind Young Wetlands Crocolisks" }),
            MakeStep(802, { ".goto 1426,12,10", ">>Grind Fen Creepers" }),
            MakeStep(803, { ".goto 1426,10,10", ".fp >> Get Menethil Harbor Flight Path" }),
            MakeStep(804, { ".goto 1426,20,10", ">>More outleveled filler" }),
        },
    }

    BQ:HandleSlashCommand("reset")
    BQ.Adapter:InvalidateCache()
    mockRxp.currentGuideSource = outleveledGuide
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(outleveledGuide)

    local stepCoords = BQ.RoutePlanner:BuildStepCoordinateMap(mockRxp.currentGuide)
    local eval = BQ.ChapterBridge:EvaluateBridge(mockRxp.currentGuide, 1, stepCoords, nil)

    assert(eval and eval.isOutleveled, "Expected Lv28 player detected as outleveling 25-27 Wetlands")
    assert(eval.hopIndex == 2 and eval.targetInfo.name == "28-30 Duskwood",
        "Expected ChapterBridge to skip 27-28 and recommend 28-30 Duskwood, got " .. tostring(eval.targetInfo and eval.targetInfo.name))
    assert(#eval.abandonList == 1 and eval.abandonList[1].questId == 9501,
        "Expected incomplete filler 9501 marked Safe to Abandon")
    assert(#eval.missedFPs == 1, "Expected Menethil Harbor .fp Flight Path preserved in Bridge wrap-up")

    local sawTurnin9502, sawPrereq9503 = false, false
    for _, wq in ipairs(eval.wrapUpQuests) do
        if wq.questId == 9502 and wq.kind == "READY_TURNIN" then sawTurnin9502 = true end
        if wq.questId == 9503 and wq.kind == "NEXT_PREREQ" then sawPrereq9503 = true end
    end
    assert(sawTurnin9502, "Expected 100%-complete quest 9502 kept as READY_TURNIN")
    assert(sawPrereq9503, "Expected Duskwood prerequisite 9503 pulled into Bridge wrap-up")

    -- Test activating Interim Bridge Route, UI Bridge tab, 1-click AbandonSafeQuests, and CancelBridge!
    local started = BQ.ChapterBridge:StartBridge(2)
    assert(started and BQ.ChapterBridge:GetActiveBridge() ~= nil, "Expected Interim Bridge activated")

    local sawAbandonStep, sawFpStep, sawNextStep = false, false, false
    for _, st in ipairs(mockRxp.currentGuide.steps) do
        if st.rxpbqBridge and st.rxpbq then
            if st.rxpbq.stage == "abandon" then sawAbandonStep = true end
            if st.rxpbq.stage == "fp" then sawFpStep = true end
            if st.rxpbq.stage == "bridge_next" then sawNextStep = true end
        end
    end
    assert(not sawAbandonStep and not sawFpStep and sawNextStep, "Default bridge must only prepare required quests and advance; cleanup and flight paths are optional")

    BQ:ToggleInspector(true, "bridge")
    assert(BQ.activeDrawerTab == "bridge", "Expected Bridge tab rendered in drawer")

    local dropped = BQ.ChapterBridge:AbandonSafeQuests(outleveledGuide)
    assert(dropped == 1 and not activeQuests[9501] and activeQuests[9502],
        "Expected AbandonSafeQuests to drop filler 9501 while keeping complete 9502!")

    BQ.ChapterBridge:CancelBridge()
    assert(BQ.ChapterBridge:GetActiveBridge() == nil, "Expected CancelBridge to clear activeBridge")

    -- Clean up test state
    playerLevel = prevLvl
    activeQuests[9501], activeQuests[9502] = nil, nil
    completeObjectives[9502] = nil
    for _, qid in ipairs({ 9501, 9502, 9503, 9504 }) do
        MOCK_QUESTS[qid] = nil
        BQ.Adapter.QuestieDB.QuestPointers[qid] = nil
    end
    BQ.Adapter:InvalidateCache()
end)

RunTest("Simultaneous Druid Class Quests (Cure Poison + Aquatic Form) both appear in sidebar, weave full chains into route, and stack back-to-back in Excursions", function()
    local prevLvl = playerLevel
    local prevUnitClass = _G.UnitClass
    playerLevel = 16
    _G.UnitClass = function() return "Druid", "DRUID", 11 end

    -- Chain A: Cure Poison (96123 -> 96124)
    MOCK_QUESTS[96123] = {
        name = "Gathering the Cure",
        requiredLevel = 14,
        questLevel = 14,
        requiredClasses = 1024,
        zoneOrSort = -263,
        nextQuestInChain = 96124,
        startedBy = { { 101 } },
        objectives = { { { 102, "Earthroot gathered", 5 } } },
        finishedBy = { { 101 } },
        xp = 950,
    }
    MOCK_QUESTS[96124] = {
        name = "Curing the Sick",
        requiredLevel = 14,
        questLevel = 14,
        requiredClasses = 1024,
        zoneOrSort = -263,
        preQuestSingle = { 96123 },
        startedBy = { { 101 } },
        objectives = { { { 102, "Sickly Deer cured", 10 } } },
        finishedBy = { { 101 } },
        xp = 1150,
    }
    -- Chain B: Aquatic Form (90029 -> 90272)
    MOCK_QUESTS[90029] = {
        name = "Trial of the Lake",
        requiredLevel = 16,
        questLevel = 16,
        requiredClasses = 1024,
        zoneOrSort = -263,
        nextQuestInChain = 90272,
        startedBy = { { 103 } },
        objectives = { { { 102, "Shrine Bauble used", 1 } } },
        finishedBy = { { 103 } },
        xp = 1100,
    }
    MOCK_QUESTS[90272] = {
        name = "Trial of the Sea Lion",
        requiredLevel = 16,
        questLevel = 16,
        requiredClasses = 1024,
        zoneOrSort = -263,
        preQuestSingle = { 90029 },
        startedBy = { { 103 } },
        finishedBy = { { 103 } },
        xp = 1350,
    }
    for _, qid in ipairs({ 96123, 96124, 90029, 90272 }) do
        BQ.Adapter.QuestieDB.QuestPointers[qid] = true
    end

    -- Even if the player is already on 96123 AND step 1 of the guide has a passive `.complete 96123,1` line,
    -- BOTH chains must still show up in `availableClassChains` and render together in the drawer!
    activeQuests[96123] = true
    BQ:HandleSlashCommand("reset")
    BQ.Adapter:InvalidateCache()

    local druidGuide = {
        key = "Forever||14-17 Darkshore",
        group = "Forever",
        name = "14-17 Darkshore",
        steps = {
            MakeStep(901, { ".goto 1426,10,10", ".complete 96123,1" }),
            MakeStep(902, { ".goto 1426,25,10", ">>Quest along the coast" }),
            MakeStep(903, { ".goto 1426,10,10", ">>Return to Auberdine" }),
            MakeStep(904, { ".goto 1426,50,10", ">>Head south" }),
        },
    }
    mockRxp.currentGuideSource = druidGuide
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(druidGuide)

    local avail = BQ.ExcursionManager.availableClassChains or {}
    local sawCure, sawAquatic = false, false
    for _, cc in ipairs(avail) do
        if cc.questId == 96123 then sawCure = true end
        if cc.questId == 90029 then sawAquatic = true end
    end
    assert(sawCure and sawAquatic, "Expected BOTH Cure Poison (96123) and Aquatic Form (90029) in availableClassChains!")

    -- Open Guide drawer and verify BOTH class quest cards render simultaneously
    BQ:ToggleInspector(true, "guide")
    local renderedCureRow, renderedAquaticRow = false, false
    for _, r in ipairs(BQ.drawerFrame.rows) do
        if r:IsShown() and r.title and r.title.txt then
            if r.title.txt:find("Gathering the Cure", 1, true) then renderedCureRow = true end
            if r.title.txt:find("Trial of the Lake", 1, true) then renderedAquaticRow = true end
        end
    end
    assert(renderedCureRow and renderedAquaticRow, "Expected BOTH Druid class quests rendered in the sidebar drawer!")

    -- Verify Route Weaving (`DeferMilestoneToRoute`) weaves the FULL chain including final quest turn-in (90272)!
    BQ.ExcursionManager:DeferMilestoneToRoute({ rootQuestId = 90029, finalQuestId = 90272 })
    local sawWoven90029, sawWoven90272Turnin = false, false
    for _, st in ipairs(mockRxp.currentGuide.steps) do
        if BQ.StepContainsQuest(st, 90029) then sawWoven90029 = true end
        if BQ.StepContainsQuest(st, 90272) then
            local stg = (st.rxpbq.stagesByQuest and st.rxpbq.stagesByQuest[90272]) or st.rxpbq.stage
            if stg == "turnin" then sawWoven90272Turnin = true end
        end
    end
    assert(sawWoven90029 and sawWoven90272Turnin, "Expected route-queued Class Chain to weave full stages including final turn-in 90272!")

    -- Verify Stacked Excursions: Start Cure Poison, then Stack Aquatic Form onto the same Excursion!
    mockRxp.GetGuideProgress = function() return 2, 902 end
    assert(BQ.ExcursionManager:StartExcursion(96123), "Expected first Excursion 96123 to start")
    assert(BQ.ExcursionManager:StartExcursion(90029), "Expected second Excursion 90029 to stack onto active Excursion")

    local roots = BQ.ExcursionManager:GetExcursionRootIds()
    assert(#roots == 2 and roots[1] == 96123 and roots[2] == 90029, "Expected 2 stacked Excursion roots (96123, 90029)")

    local excCurePos, excAquaticPos, excRetPos
    for idx, st in ipairs(mockRxp.currentGuide.steps) do
        if st.rxpbqExcursion and st.rxpbq then
            if st.rxpbq.questId == 96124 then excCurePos = excCurePos or idx end
            if st.rxpbq.questId == 90029 then excAquaticPos = excAquaticPos or idx end
            if st.rxpbq.stage == "return" then excRetPos = idx end
        end
    end
    assert(excCurePos and excAquaticPos and excRetPos and excCurePos < excAquaticPos and excAquaticPos < excRetPos,
        "Expected stacked Excursion steps ordered: Cure Poison -> Aquatic Form -> Optimal Return")

    -- Drop just Cure Poison from stacked Excursion -> Aquatic Form stays active!
    BQ.ExcursionManager:RemoveFromExcursion(96123)
    local afterDropRoots = BQ.ExcursionManager:GetExcursionRootIds()
    assert(#afterDropRoots == 1 and afterDropRoots[1] == 90029, "Expected 90029 to remain active after dropping 96123")

    BQ.ExcursionManager:CancelExcursion()
    mockRxp.GetGuideProgress = function() return 1, nil end
    activeQuests[96123] = nil
    playerLevel = prevLvl
    _G.UnitClass = prevUnitClass
    for _, qid in ipairs({ 96123, 96124, 90029, 90272 }) do
        MOCK_QUESTS[qid] = nil
        BQ.Adapter.QuestieDB.QuestPointers[qid] = nil
    end
    BQ:HandleSlashCommand("reset")
    BQ.Adapter:InvalidateCache()
end)

RunTest("ForeverDungeonJournal deep-link opens exact quest page for dungeon quests, while non-dungeon quests open GuideWeaver's visual Chain & Loot Window + inline item pills", function()
    local openedFDJ = nil

    -- 1. Non-dungeon quest (3002 -> ... -> 3005 with Rare Sword 9001 ahead!) opens GuideWeaver's native Chain & Loot Window!
    _G.ForeverDungeonJournal_NS = nil
    local okVis, labelVis = BQ.Adapter:OpenExternalQuestView(3002, nil)
    assert(okVis and labelVis == "Chain & Loot", "Expected non-dungeon quest to open visual Chain & Loot Window, got " .. tostring(labelVis))
    assert(BQ.chainLootFrame and BQ.chainLootFrame:IsShown(), "Expected RXPBestQuestChainLootFrame shown")
    assert(#BQ.chainLootFrame.stepRows >= 5, "Expected all 5 steps (3001..3005) rendered in Chain & Loot timeline")
    assert(BQ.chainLootFrame.lootCards[1] and BQ.chainLootFrame.lootCards[1]:IsShown(),
        "Expected physical loot card rendered for downstream finale reward Sword of the Ancients (9001)")
    assert(BQ.chainLootFrame.lootCards[1].icon.texturePath ~= nil, "Expected real item icon texture assigned to loot card")
    assert(BQ.chainLootFrame.lootCards[1].nameFs.txt:find("Sword of the Ancients", 1, true),
        "Expected Sword of the Ancients displayed on physical loot card")

    -- Verify inline hoverable item pills inside expanded Guide drawer row too!
    mockRxp.currentGuideSource = testGuide
    mockRxp.currentGuide = mockRxp.ProcessGuideTable(testGuide)
    BQ:ToggleInspector(true, "guide")
    -- Row 1 in Guide tab is NEEDS YOUR CALL -> 3002 ("Kalimdor Followup")
    local targetRow = nil
    for _, r in ipairs(BQ.drawerFrame.rows) do
        if r:IsShown() and r.title and r.title.txt:find("Kalimdor Followup", 1, true) then
            targetRow = r
            break
        end
    end
    assert(targetRow and targetRow.scripts["OnClick"], "Expected clickable Kalimdor Followup row in Guide tab")
    targetRow.scripts["OnClick"](targetRow, "LeftButton")
    assert(BQ.expandedRowKey == "cand:3002", "Expected clicking row to expand cand:3002")
    assert(targetRow.itemPills[1] and targetRow.itemPills[1]:IsShown()
        and targetRow.itemPills[1].label.txt:find("Sword of the Ancients", 1, true),
        "Expected physical hoverable item pill for Sword of the Ancients inside expanded drawer card!")

    -- 2. With ForeverDungeonJournal installed -> dungeon quests deep-link directly to exact dungeon wing + quest index!
    local fdjFrameShown = false
    _G.ForeverDungeonJournalFrame = { Show = function() fdjFrameShown = true end }
    _G.ForeverDungeonJournal_NS = {
        DB = {
            ["The Deadmines"] = {
                quests = {
                    {
                        id = 7002,
                        name = "The Defias Brotherhood",
                        faction = "Alliance",
                        pickup = "Gryan Stoutmantle, Sentinel Hill, Westfall",
                        objective = "Bring Edwin VanCleef's head to Gryan Stoutmantle.",
                        rewardItems = { { 9001, "Chausses of Westfall", 3 } },
                    },
                },
            },
        },
        OpenSearchResult = function(payload)
            openedFDJ = payload
        end,
    }

    local ctx = BQ.Adapter:GetQuestContextInfo(7002, nil, "The Deadmines")
    assert(ctx and ctx.externalProvider == "FDJ" and ctx.externalLabel == "Dungeon Journal",
        "Expected ForeverDungeonJournal detected as provider for quest 7002")
    assert(ctx.pickupText:find("Gryan Stoutmantle", 1, true), "Expected FDJ pickup metadata surfaced in context")

    local okFDJ, labelFDJ = BQ.Adapter:OpenExternalQuestView(7002, "The Deadmines")
    assert(okFDJ and labelFDJ == "Dungeon Journal" and fdjFrameShown, "Expected ForeverDungeonJournalFrame shown")
    assert(openedFDJ and openedFDJ.kind == "quest" and openedFDJ.mode == "quests"
        and openedFDJ.dungeonName == "The Deadmines" and openedFDJ.questIndex == 1,
        "Expected FDJ.OpenSearchResult deep-linked to exact questIndex 1 on The Deadmines")

    -- 3. Test inline row click-to-expand & Dungeon Picker menu in Dungeons tab
    BQ.DungeonPrep:ResetCache()
    BQ:ToggleInspector(true, "dungeons")
    assert(BQ.drawerFrame.rows[1] and BQ.drawerFrame.rows[1].scripts["OnClick"], "Expected clickable Dungeon quest card")
    BQ.drawerFrame.rows[1].scripts["OnClick"](BQ.drawerFrame.rows[1], "LeftButton")
    assert(BQ.expandedRowKey == "dung:7002", "Expected clicking Deadmines row to expand inline detail card")
    assert(BQ.drawerFrame.rows[1].detailText:IsShown() and BQ.drawerFrame.rows[1].detailText.txt:find("Gryan Stoutmantle", 1, true),
        "Expected expanded inline detail card to display Start / Goal / Chain / Payoff")
    assert(BQ.drawerFrame.rows[1].detailBtn1:IsShown() and BQ.drawerFrame.rows[1].detailBtn1.label.txt:find("Open Dungeon Journal", 1, true),
        "Expected 'Open Dungeon Journal' button inside expanded card")

    BQ:ShowDungeonPickerMenu(BQ.drawerFrame.dungPickerBtn)
    assert(BQ.dungeonPickerMenu and BQ.dungeonPickerMenu:IsShown(), "Expected clickable Dungeon Picker dropdown menu shown")

    -- Clean up mock globals
    _G.ForeverDungeonJournal_NS = nil
    _G.ForeverDungeonJournalFrame = nil
    BQ.DungeonPrep:ResetCache()
end)

RunTest("10-step outdoor-zone-tagged dungeon chain (`#92753 Destruction in Deadmines` with step 1 completed) is discovered, not hidden by depth>6, and weaves all 8 remaining pre-reqs", function()
    -- Build 9 outdoor Westfall quests (92742..92752) + item-started 92753 tagged under Westfall (zoneOrSort = 40, NOT 1581!)
    local chainIds = { 92742, 92744, 92745, 92747, 92748, 92749, 92750, 92751, 92752, 92753 }
    for i, qid in ipairs(chainIds) do
        MOCK_QUESTS[qid] = {
            name = (qid == 92753) and "Destruction in Deadmines" or ("Westfall Chain Step " .. tostring(i)),
            requiredLevel = 9,
            questLevel = 16,
            zoneOrSort = 40, -- Westfall outdoor zone ID (NOT 1581 Deadmines!)
            -- Intentionally omit preQuestSingle on 92753 to mirror item-started quest bridged via QUEST_PREREQ_CHAINS!
            preQuestSingle = (i > 1 and qid ~= 92753) and { chainIds[i - 1] } or nil,
            startedBy = { { 101 } },
            finishedBy = { { 101 } },
            xp = 950,
        }
        BQ.Adapter.QuestieDB.QuestPointers[qid] = true
    end

    -- Player already completed step 1 (`92742 Testing the Wells`), leaving 8 outdoor pre-reqs (92744..92752)!
    completedQuests[92742] = true

    _G.ForeverDungeonJournal_NS = {
        DB = {
            ["The Deadmines"] = {
                level = "17-26",
                quests = {
                    { id = 7002, name = "The Defias Brotherhood", faction = "Alliance" },
                    { id = 92753, name = "Destruction in Deadmines", faction = "Alliance", pickup = "Use Extra-Destructive Explosives" },
                },
            },
        },
        QUEST_PREREQ_CHAINS = {
            [92753] = {
                { id = 92742, name = "Testing the Wells" },
                { id = 92744, name = "Murloc Gills" },
                { id = 92745, name = "The State of the Mines" },
                { id = 92747, name = "Moonbrook Espionage" },
                { id = 92748, name = "Explosive Consultation" },
                { id = 92749, name = "A Dynamite Plan" },
                { id = 92750, name = "Detonation at a Distance" },
                { id = 92751, name = "Detonation at a Distance" },
                { id = 92752, name = "Explosive Consultation" },
                { id = 92753, name = "Destruction in Deadmines" },
            },
        },
        OpenSearchResult = function() end,
    }

    BQ.Adapter:InvalidateCache()
    BQ.DungeonPrep:ResetCache()

    local eval = BQ.DungeonPrep:EvaluateDungeon(1581)
    local found92753 = nil
    for _, e in ipairs(eval and eval.entries or {}) do
        if e.questId == 92753 then found92753 = e end
    end
    assert(found92753, "Expected outdoor-tagged #92753 Destruction in Deadmines discovered in Deadmines list!")
    assert(found92753.status == "NEEDS_CHAIN" and #found92753.prereqIds == 8,
        "Expected all 8 remaining outdoor prerequisites (92744..92752) resolved without hitting depth>6 LOCKED, got " .. tostring(found92753 and #found92753.prereqIds))

    -- Queue #92753 and verify ChainResolver weaves all 8 remaining outdoor steps onto the route!
    BQ:SetDungeonQuestQueued(92753, true)
    local wovenGuide = mockRxp.ProcessGuideTable(testGuide)
    local woveFirstMissing, woveLastMissing = false, false
    for _, st in ipairs(wovenGuide.steps) do
        if BQ.StepContainsQuest(st, 92744) then woveFirstMissing = true end
        if BQ.StepContainsQuest(st, 92752) then woveLastMissing = true end
    end
    assert(woveFirstMissing and woveLastMissing, "Expected queued #92753 to weave steps 2..9 (92744..92752) onto route!")

    -- Clean up
    BQ:SetDungeonQuestQueued(92753, false)
    completedQuests[92742] = nil
    _G.ForeverDungeonJournal_NS = nil
    for _, qid in ipairs(chainIds) do
        MOCK_QUESTS[qid] = nil
        BQ.Adapter.QuestieDB.QuestPointers[qid] = nil
    end
    BQ.Adapter:InvalidateCache()
    BQ.DungeonPrep:ResetCache()
end)

assert(loadfile("tests/reliability_tests.lua"))()({
    BQ=BQ, RunTest=RunTest, rxp=mockRxp, MakeStep=MakeStep, quests=MOCK_QUESTS,
    active=activeQuests, completed=completedQuests, events=registeredEvents,
})
assert(loadfile("tests/feedback_tests.lua"))()({
    BQ=BQ, RunTest=RunTest, rxp=mockRxp, MakeStep=MakeStep, quests=MOCK_QUESTS,
    items=MOCK_ITEMS, npcs=MOCK_NPCS, bags=bagItemCounts, active=activeQuests,
    completed=completedQuests, complete=completeObjectives, events=registeredEvents,
})
assert(loadfile("tests/ux_tests.lua"))()({
    BQ=BQ, RunTest=RunTest, rxp=mockRxp, MakeStep=MakeStep, quests=MOCK_QUESTS,
    active=activeQuests, complete=completeObjectives, events=registeredEvents,
})
assert(loadfile("tests/performance_tests.lua"))()({
    BQ=BQ, RunTest=RunTest, rxp=mockRxp, active=activeQuests, complete=completeObjectives, completed=completedQuests, events=registeredEvents,
})
assert(loadfile("tests/dismissal_tests.lua"))()({BQ=BQ,rxp=mockRxp,RunTest=RunTest,MakeStep=MakeStep,quests=MOCK_QUESTS})
print(string.format("\nALL %d TEST SUITES PASSED SUCCESSFULLY!", passed))
