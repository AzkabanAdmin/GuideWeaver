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

_G.GetTime = function() return 1000 end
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
    GetNumQuestLogEntries = function() return activeQuestLogCount + 3, activeQuestLogCount end,
    GetMaxNumQuestsCanAccept = function() return 20 end,
    IsUnitOnQuest = function() return false end,
}

_G.C_Timer = {
    After = function(_, fn) fn() end,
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
}

_G.C_Item = {
    GetItemInfo = function(itemId)
        local it = MOCK_ITEMS[itemId]
        if not it then return nil end
        return it.name, "|cff0070dd|Hitem:" .. itemId .. "|h[" .. it.name .. "]|h|r", it.quality, it.itemLevel, 20, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 135349, 1000, it.class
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
                tbl.RegisterEvent = function() end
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
    "Settings.lua",
    "GuideStepIndex.lua",
    "PayoffAnalyzer.lua",
    "ChainResolver.lua",
    "DungeonPrep.lua",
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
    chunk("RXPBestQuest", sharedNs)
end

local BQ = _G.RXPBestQuest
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
        if st.rxpbq and st.rxpbq.questId == 1001 then
            if st.rxpbq.stage == "accept" then posAccept = idx end
            if st.rxpbq.stage == "complete" then posComplete = idx end
            if st.rxpbq.stage == "turnin" then posTurnin = idx end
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
        if st.rxpbq and st.rxpbq.questId == 1003 then has1003 = true end
        if st.rxpbq and st.rxpbq.questId == 1004 then has1004 = true end
    end
    assert(has1003, "Expected close breadcrumb 1003 to be injected")
    assert(not has1004, "Expected far breadcrumb 1004 not to be injected")
end)

RunTest("Recovers worthwhile optional cross-guide turn-in 2001 and respects toggle", function()
    local has2001 = false
    for _, st in ipairs(result.steps) do
        if st.rxpbq and st.rxpbq.questId == 2001 then has2001 = true end
    end
    assert(has2001, "Expected optional cross-guide quest 2001 pickup/complete to be injected")

    BQ.db.profile.includeOptionalTurnIns = false
    local resDisabled = mockRxp.ProcessGuideTable(testGuide)
    local hasWhenDisabled = false
    for _, st in ipairs(resDisabled.steps) do
        if st.rxpbq and st.rxpbq.questId == 2001 then hasWhenDisabled = true end
    end
    assert(not hasWhenDisabled, "Expected 2001 NOT to be injected when includeOptionalTurnIns = false")
    BQ.db.profile.includeOptionalTurnIns = true
end)

RunTest("Lookahead (#next) injects nearby prerequisite 5001 for next guide chapter", function()
    local has5001 = false
    for _, st in ipairs(result.steps) do
        if st.rxpbq and st.rxpbq.questId == 5001 then has5001 = true end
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
        assert(not (st.rxpbq and st.rxpbq.targetQuestId == 1002), "Ignored quest 1002 should not be injected")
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
        if st.rxpbq and st.rxpbq.questId == 4001 and st.rxpbq.stage == "accept" then
            recovered4001 = true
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

RunTest("Woven steps carry chain-link badge in step.title and step-list visible note (hideTooltip == false)", function()
    local checkedWoven = false
    for _, st in ipairs(result.steps) do
        if st.rxpbq and st.rxpbq.questId == 1001 then
            assert(st.title and st.title:find("Woven Step"), "Expected Woven Step title badge on injected step")
            local foundVisibleNote = false
            for _, el in ipairs(st.elements) do
                if el.rxpbqNote and el.hideTooltip == false and el.text:find("UI%-FriendsFrame%-Link") then
                    foundVisibleNote = true
                end
            end
            assert(foundVisibleNote, "Expected chain-link icon note visible in scrollable step list")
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
        if st.rxpbq and st.rxpbq.questId == 7001 then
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
            local t = {}
            function t:SetColorTexture() end
            function t:SetHeight() end
            function t:SetPoint() end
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

print(string.format("\nALL %d TEST SUITES PASSED SUCCESSFULLY!", passed))
