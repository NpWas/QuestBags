-- QuestBags: which things in your bags belong to a quest - the ones a quest in your log needs, the ones that
-- start a quest, and the ones left over from quests that aren't in your log (done, dropped, never taken),
-- which can be deleted.
--
-- This file works that out; QuestBags.lua shows it (window, marks in Baganator's bags, tooltip, chat line).
--
-- Which quest an item is for comes from Questie's database (the QuestieDB add-on, LibQuestieDB): each
-- quest's objective items, the item it hands you, the items it needs, the items that start it. The database
-- has no list by item, so every quest is read once after login, a few milliseconds a frame. The quest log's
-- own objectives count too ("Saw Blade: 3/8" names an item), so a quest the database lacks still marks its
-- items as needed.
--
-- A leftover is only ever a quest item (item class Quest): cloth or meat a quest also asks for is never
-- one. Items for a repeatable quest are left alone as well: those hand-ins never sit in the quest log.
local _, ns = ...

local pairs, ipairs, type, select, pcall, tostring = pairs, ipairs, type, select, pcall, tostring
local C_Timer = _G.C_Timer

local QUEST_CLASS = _G.Enum and _G.Enum.ItemClass and _G.Enum.ItemClass.Questitem or 12
local BUDGET = 4 -- milliseconds a frame spent reading the database
local WAIT = 60  -- seconds to wait for Questie to finish starting (it corrects the database as it starts)

local uses, starts = {}, {} -- item id -> { quest id, ... }: the quests that want it, the quests it starts
local verdicts, states = {}, {}
ns.uses, ns.starts = uses, starts
ns.log, ns.wanted, ns.bags, ns.order = {}, {}, {}, {}
ns.groups = { needed = {}, starts = {}, done = {}, open = {} }

----------------------------------------------------------------------------- Questie's database
local function Lib()
	local lib = _G.LibQuestieDB
	if type(lib) == 'table' and type(lib.Quest) == 'table' and type(lib.Item) == 'table' then return lib end
end

-- One field of a quest or an item; nil when the database has none, or isn't there.
local function Field(entity, id, key)
	local lib = Lib()
	if not lib then return nil end
	local ok, value = pcall(lib[entity].Get, id, key)
	if ok then return value end
end
ns.Field = Field

local function Link(map, item, quest)
	if type(item) ~= 'number' or item <= 0 then return end
	local list = map[item]
	if not list then
		list = {}
		map[item] = list
	end
	for i = 1, #list do
		if list[i] == quest then return end
	end
	list[#list + 1] = quest
end

-- A quest's items. Lists come as the database stores them, maybe with gaps: pairs, not ipairs.
local function ReadQuest(id)
	local objectives = Field('Quest', id, 'objectives')
	local wanted = type(objectives) == 'table' and objectives[3] -- { { item id, text }, ... }
	if type(wanted) == 'table' then
		for _, entry in pairs(wanted) do
			if type(entry) == 'table' then Link(uses, entry[1], id) end
		end
	end
	Link(uses, Field('Quest', id, 'sourceItemId'), id) -- handed to you with the quest
	local needs = Field('Quest', id, 'requiredSourceItems')
	if type(needs) == 'table' then
		for _, item in pairs(needs) do Link(uses, item, id) end
	end
	local startedBy = Field('Quest', id, 'startedBy') -- { npcs, objects, items }
	local items = type(startedBy) == 'table' and startedBy[3]
	if type(items) == 'table' then
		for _, item in pairs(items) do Link(starts, item, id) end
	end
	local extras = Field('Quest', id, 'extraObjectives') -- { { places, icon, text, objective, { { kind, id } } }, ... }
	if type(extras) == 'table' then
		for _, extra in pairs(extras) do
			local refs = type(extra) == 'table' and extra[5]
			if type(refs) == 'table' then
				for _, ref in pairs(refs) do
					if type(ref) == 'table' and ref[1] == 'item' then Link(uses, ref[2], id) end
				end
			end
		end
	end
end

local ids, at, waited, waiting = nil, 1, 0, false

local function Step()
	if not ids then return end
	local clock = _G.debugprofilestop
	local stop = clock() + BUDGET
	local n = #ids
	while at <= n do
		ReadQuest(ids[at])
		at = at + 1
		if clock() >= stop then break end
	end
	if at > n then
		ids, ns.progress, ns.ready = nil, nil, true
		if ns.onReady then ns.onReady() end
	else
		ns.progress = (at - 1) / n
		if ns.onProgress then ns.onProgress() end
		C_Timer.After(0, Step)
	end
end

-- Start reading every quest (once). With Questie loaded, not before it has started.
function ns.Start()
	if ns.ready or ids then return end
	local lib = Lib()
	if not lib then return end
	local questie = _G.Questie
	if type(questie) == 'table' and questie.started ~= true and waited < WAIT then
		if not waiting then -- (one look a second, however often we're asked)
			waiting, waited = true, waited + 1
			C_Timer.After(1, function()
				waiting = false
				ns.Start()
			end)
		end
		return
	end
	local ok, list = pcall(lib.Quest.GetAllIds)
	if not ok or type(list) ~= 'table' then return end
	ids, at, ns.progress = list, 1, 0
	Step()
end

-- Something to say: the quests have been read, or there's no database to read (the quest log still counts).
function ns.Usable()
	return ns.ready or not Lib()
end

----------------------------------------------------------------------------- quests
local raceFlag, classFlag

-- Does a race or class mask include the player? No mask: everyone. (Arithmetic: the masks pass 32 bits.)
local function Mine(mask, flag)
	if type(mask) ~= 'number' or mask == 0 or not flag then return true end
	return mask % (2 * flag) >= flag
end

local function Flags()
	if raceFlag == nil then
		local lib = Lib()
		local byId = lib and type(lib.Enum) == 'table' and lib.Enum.raceMaskById
		local raceID = select(3, _G.UnitRace('player'))
		raceFlag = type(byId) == 'table' and raceID and byId[raceID] or false
		local classID = select(3, _G.UnitClass('player'))
		classFlag = classID and 2 ^ (classID - 1) or false
	end
	return raceFlag, classFlag
end

local function Done(id)
	local flagged = _G.C_QuestLog and _G.C_QuestLog.IsQuestFlaggedCompleted
	return flagged and flagged(id) or false
end

-- 'log': in your quest log. 'done': finished. 'never': not for this character. 'gone': no longer on offer
-- (the quest it belongs to is finished, or the one you chose instead of it is). 'repeat': can be handed in
-- again and again. 'open': none of those - dropped, or not taken yet.
local function State(id)
	local state = states[id]
	if state then return state end
	local flags = Field('Quest', id, 'specialFlags')
	local repeatable = type(flags) == 'number' and flags % 2 >= 1
	if ns.log[id] then
		state = 'log'
	elseif not repeatable and Done(id) then
		state = 'done'
	else
		local race, class = Flags()
		local parent = Field('Quest', id, 'parentQuest')
		if not Mine(Field('Quest', id, 'requiredRaces'), race) or not Mine(Field('Quest', id, 'requiredClasses'), class) then
			state = 'never'
		elseif type(parent) == 'number' and parent > 0 and Done(parent) then
			state = 'gone' -- (a quest inside another: only while that one is in the log)
		else
			local exclusive = Field('Quest', id, 'exclusiveTo')
			if type(exclusive) == 'table' then
				for _, other in pairs(exclusive) do
					if Done(other) then state = 'gone' end
				end
			end
		end
		state = state or (repeatable and 'repeat') or 'open'
	end
	states[id] = state
	return state
end
ns.State = State

function ns.QuestName(id)
	local name = ns.log[id]
	if not name or name == '' then name = Field('Quest', id, 'name') end
	if (not name or name == '') and _G.C_QuestLog and _G.C_QuestLog.GetTitleForQuestID then
		name = _G.C_QuestLog.GetTitleForQuestID(id)
	end
	if not name or name == '' then name = 'Quest ' .. tostring(id) end
	return name
end

-- The item an objective line names: "Saw Blade: 3/8" or "3/8 Saw Blade".
local function ObjectiveItem(text)
	text = text:gsub('^%s*%d+%s*/%s*%d+%s+', ''):gsub('%s*:%s*%d+%s*/%s*%d+%s*$', '')
	text = text:gsub('%s*%([^()]*%)%s*$', ''):gsub('^%s+', ''):gsub('%s+$', '')
	return text:lower()
end

-- The quest log: quest id -> title, and lower-case item name -> { { quest, have, need }, ... }.
local function ReadLog()
	local log, wanted = {}, {}
	local Q = _G.C_QuestLog
	if not (Q and Q.GetNumQuestLogEntries and Q.GetInfo) then return log, wanted end
	for i = 1, (Q.GetNumQuestLogEntries()) or 0 do
		local info = Q.GetInfo(i)
		local id = info and not info.isHeader and info.questID
		if id and id > 0 then
			log[id] = info.title or ''
			local objectives = Q.GetQuestObjectives and Q.GetQuestObjectives(id)
			if type(objectives) == 'table' then
				for _, o in ipairs(objectives) do
					if o.type == 'item' and type(o.text) == 'string' then
						local name = ObjectiveItem(o.text)
						if name ~= '' then
							wanted[name] = wanted[name] or {}
							table.insert(wanted[name], { quest = id, have = o.numFulfilled, need = o.numRequired })
						end
					end
				end
			end
		end
	end
	return log, wanted
end

----------------------------------------------------------------------------- bags
-- What you carry: one entry an item ({ id, count, bag, slot (its first stack), name, link, icon, quest
-- (the quest the game says it starts) }), in bag order and by item id.
local function ReadBags()
	local order, bags = {}, {}
	local C = _G.C_Container
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return order, bags end
	for bag = 0, _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4 do
		for slot = 1, C.GetContainerNumSlots(bag) or 0 do
			local info = C.GetContainerItemInfo(bag, slot)
			local id = info and info.itemID
			if id then
				local e = bags[id]
				if not e then
					local link = info.hyperlink
					e = { id = id, count = 0, bag = bag, slot = slot, link = link, icon = info.iconFileID,
						name = info.itemName or (type(link) == 'string' and link:match('%[(.-)%]')) or nil }
					bags[id] = e
					order[#order + 1] = e
				end
				e.count = e.count + (info.stackCount or 1)
				local quest = C.GetContainerItemQuestInfo and C.GetContainerItemQuestInfo(bag, slot)
				if type(quest) == 'table' and type(quest.questID) == 'number' and quest.questID > 0 then
					e.quest = quest.questID
				end
			end
		end
	end
	return order, bags
end

function ns.ItemName(id)
	local e = ns.bags[id]
	local name = e and e.name
	if not name and _G.C_Item and _G.C_Item.GetItemInfo then name = _G.C_Item.GetItemInfo(id) end
	return name or Field('Item', id, 'name')
end

local function QuestItem(id)
	local class
	if _G.C_Item and _G.C_Item.GetItemInfoInstant then class = select(6, _G.C_Item.GetItemInfoInstant(id)) end
	if class == nil then class = Field('Item', id, 'class') end
	return class == QUEST_CLASS
end

----------------------------------------------------------------------------- verdicts
local OVER = { done = ': done', never = ': not for you', gone = ': no longer on offer' } -- states with nothing left to do

-- What an item is to your quests: nil (nothing to say), or { kind, quests = { { id, state, starts, have,
-- need }, ... } } where kind is
--   'needed'  a quest in your log wants it (quests: those)
--   'starts'  it starts a quest you can still do
--   'done'    a quest item whose quests are all finished, not for this character or gone: safe to delete
--   'open'    a quest item for quests that aren't in your log and aren't finished: dropped, or not taken yet
local function Judge(id)
	local quests, seen = {}, {}
	local function add(quest, starter)
		if type(quest) ~= 'number' or quest <= 0 then return nil end
		local q = seen[quest]
		if not q then
			q = { id = quest, state = State(quest) }
			seen[quest] = q
			quests[#quests + 1] = q
		end
		if starter then q.starts = true end
		return q
	end
	for _, quest in ipairs(uses[id] or {}) do add(quest) end
	local related = Field('Item', id, 'relatedQuests')
	if type(related) == 'table' then
		for _, quest in pairs(related) do add(quest) end
	end
	for _, quest in ipairs(starts[id] or {}) do add(quest, true) end
	add(Field('Item', id, 'startQuest'), true)
	add(ns.bags[id] and ns.bags[id].quest, true)
	local name = ns.ItemName(id)
	for _, want in ipairs(name and ns.wanted[name:lower()] or {}) do -- the quest log's own word
		local q = add(want.quest)
		if q then q.have, q.need = want.have, want.need end
	end

	local inLog, toStart = {}, {}
	local kept, finished = false, true
	for _, q in ipairs(quests) do
		if q.state == 'log' then
			inLog[#inLog + 1] = q
		elseif q.starts and (q.state == 'open' or q.state == 'repeat') then
			toStart[#toStart + 1] = q
		end
		if q.state == 'repeat' then kept = true end
		if not OVER[q.state] then finished = false end
	end
	if #inLog > 0 then return { kind = 'needed', quests = inLog } end
	if #toStart > 0 then return { kind = 'starts', quests = toStart } end
	if #quests == 0 or kept or not QuestItem(id) then return nil end
	if finished then return { kind = 'done', quests = quests } end
	table.sort(quests, function(a, b) return (a.state == 'open') and (b.state ~= 'open') end) -- the open ones first
	return { kind = 'open', quests = quests }
end

function ns.Verdict(id)
	if type(id) ~= 'number' or not ns.Usable() then return nil end
	local v = verdicts[id]
	if v == nil then
		v = Judge(id) or false
		verdicts[id] = v
	end
	return v or nil
end

-- A verdict in a few words, for a list row.
function ns.Reason(v)
	local q = v.quests[1]
	local name = ns.QuestName(q.id)
	local more = #v.quests > 1 and (' (+%d)'):format(#v.quests - 1) or ''
	if v.kind == 'needed' then
		if q.have and q.need then return ('%s %d/%d%s'):format(name, q.have, q.need, more) end
		return name .. more
	elseif v.kind == 'starts' then
		return 'starts ' .. name .. more
	elseif v.kind == 'done' then
		return name .. OVER[q.state] .. more
	end
	return name .. ': not in your log' .. more
end

-- One line a quest, for a tooltip.
function ns.QuestLine(q)
	local name = ns.QuestName(q.id)
	local level = Field('Quest', q.id, 'questLevel')
	if type(level) == 'number' and level > 0 then name = ('[%d] %s'):format(level, name) end
	if q.state == 'log' then
		if q.have and q.need then return name, ('%d/%d'):format(q.have, q.need) end
		return name, 'in your log'
	elseif OVER[q.state] then
		return name, OVER[q.state]:sub(3)
	elseif q.state == 'repeat' then
		return name, 'repeatable'
	end
	return name, q.starts and 'not started' or 'not in your log'
end

-- Read the quest log and the bags again. Returns the groups (kind -> { { item, verdict }, ... }, by name),
-- and whether any item's verdict or the set of quests in the log changed since the last time.
function ns.Refresh()
	ns.log, ns.wanted = ReadLog()
	ns.order, ns.bags = ReadBags()
	_G.wipe(verdicts)
	_G.wipe(states)
	local groups = { needed = {}, starts = {}, done = {}, open = {} }
	local parts = {}
	for id in pairs(ns.log) do parts[#parts + 1] = 'q' .. id end
	if ns.Usable() then
		for _, e in ipairs(ns.order) do
			local v = ns.Verdict(e.id)
			if v then
				e.name = e.name or ns.ItemName(e.id) or ('Item ' .. e.id)
				local list = groups[v.kind]
				list[#list + 1] = { item = e, verdict = v }
				parts[#parts + 1] = e.id .. v.kind
			end
		end
	end
	for _, list in pairs(groups) do
		table.sort(list, function(a, b)
			if a.item.name ~= b.item.name then return a.item.name < b.item.name end
			return a.item.id < b.item.id
		end)
	end
	table.sort(parts)
	local signature = table.concat(parts, ' ')
	local changed = signature ~= ns.signature
	ns.signature, ns.groups = signature, groups
	return groups, changed
end
