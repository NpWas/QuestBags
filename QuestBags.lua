-- QuestBags: what you see (Items.lua works out what each item is to your quests).
--   /questbags (or /qbags)   a window: what a quest in your log needs, what starts a quest, what is left over.
--                            Click a leftover to pick it up; dropped outside the bags the game asks to destroy it.
--   Baganator                a mark in a corner of each such item (Baganator's Icon Corners settings place it).
--   item tooltips            a leftover in your bags says which quest it was for.
--   chat                     one line when something in your bags turns out to be a leftover (/questbags chat).
-- Nothing is deleted by the add-on itself.
local _, ns = ...

local CreateFrame, C_Timer, ipairs, pairs, type = _G.CreateFrame, _G.C_Timer, ipairs, pairs, type

local PREFIX = '|cff33ff99Quest Bags|r: '
local WIDTH, HEIGHT, ROW = 470, 360, 20
local SOON = 0.5  -- seconds from a bag or quest log change to the next look (a turn-in changes both)
local MOST = 4    -- items named in a chat line
local QUESTION = 'Interface\\Icons\\INV_Misc_QuestionMark'

local GROUPS = {
	{ kind = 'needed', title = 'Needed for quests in your log', color = '40e060',
		mark = 'Interface\\RaidFrame\\ReadyCheck-Ready',
		help = 'A quest in your log asks for these, or handed them to you.' },
	{ kind = 'starts', title = 'Starts a quest', color = 'ffd100',
		mark = 'Interface\\GossipFrame\\AvailableQuestIcon',
		help = 'Use these to take a quest you haven\'t done.' },
	{ kind = 'done', title = 'Left over: safe to delete', color = 'ff5040',
		mark = 'Interface\\RaidFrame\\ReadyCheck-NotReady',
		help = 'Quest items whose quests are all finished, no longer on offer, or not for your character.' },
	{ kind = 'open', title = 'For quests not in your log', color = 'ff9933',
		mark = 'Interface\\RaidFrame\\ReadyCheck-Waiting',
		help = 'Quest items for quests you dropped or haven\'t taken. Delete them unless you mean to take the quest: they would count again.' },
}
local BY_KIND = {}
for _, g in ipairs(GROUPS) do BY_KIND[g.kind] = g end

local frame, content, status
local rows = {}
local Update

local function DB()
	_G.QuestBagsDB = _G.QuestBagsDB or {}
	return _G.QuestBagsDB
end

local function Leftover(v) return v.kind == 'done' or v.kind == 'open' end

----------------------------------------------------------------------------- tooltips
local function AddLines(tooltip, v)
	local g = BY_KIND[v.kind]
	tooltip:AddLine(('|cff%s%s|r'):format(g.color, g.title))
	for i, q in ipairs(v.quests) do
		if i > 6 then
			tooltip:AddLine(('  and %d more'):format(#v.quests - 6), 0.7, 0.7, 0.7)
			break
		end
		local left, right = ns.QuestLine(q)
		tooltip:AddDoubleLine('  ' .. left, right, 1, 1, 1, 0.7, 0.7, 0.7)
	end
end

-- A leftover you carry says so on its tooltip, wherever it is shown.
local function OnItemTooltip(tooltip, id)
	if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then return end
	if type(id) ~= 'number' or not ns.bags[id] then return end
	local v = ns.Verdict(id)
	if v and Leftover(v) then AddLines(tooltip, v) end
end

if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall and _G.Enum and _G.Enum.TooltipDataType then
	_G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, function(tooltip, data)
		OnItemTooltip(tooltip, type(data) == 'table' and data.id or nil)
	end)
elseif _G.GameTooltip and _G.GameTooltip:HasScript('OnTooltipSetItem') then
	_G.GameTooltip:HookScript('OnTooltipSetItem', function(tooltip)
		local _, link = tooltip:GetItem()
		OnItemTooltip(tooltip, type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil)
	end)
end

----------------------------------------------------------------------------- the window
local function RowEnter(row)
	local tip = _G.GameTooltip
	tip:SetOwner(row, 'ANCHOR_RIGHT')
	local entry = row.entry
	if not entry then -- a heading: what the group means
		tip:AddLine(row.group.title, 1, 1, 1)
		tip:AddLine(row.group.help, nil, nil, nil, true)
		tip:Show()
		return
	end
	tip:SetBagItem(entry.item.bag, entry.item.slot)
	if Leftover(entry.verdict) then -- (the item's own tooltip has the quests already: OnItemTooltip)
		tip:AddLine('Click to pick it up, then click outside your bags to destroy it.', 0.6, 0.6, 0.6, true)
	else
		AddLines(tip, entry.verdict)
	end
	tip:Show()
end

local function RowClick(row)
	local entry = row.entry
	if not entry then return end
	local item = entry.item
	if _G.IsModifiedClick and _G.IsModifiedClick('CHATLINK') then
		if item.link and _G.ChatEdit_InsertLink then _G.ChatEdit_InsertLink(item.link) end
		return
	end
	if not Leftover(entry.verdict) then return end
	local C = _G.C_Container
	local info = C.GetContainerItemInfo(item.bag, item.slot)
	if not (info and info.itemID == item.id) then -- (the bags changed since the list was made)
		Update()
		return
	end
	if _G.ClearCursor then _G.ClearCursor() end -- (an item already on the cursor would be put down in that slot)
	C.PickupContainerItem(item.bag, item.slot)
end

local function NewRow(i)
	local row = CreateFrame('Button', nil, content)
	row:SetHeight(ROW)
	row:SetPoint('TOPLEFT', content, 'TOPLEFT', 0, -(i - 1) * ROW)
	row:SetPoint('TOPRIGHT', content, 'TOPRIGHT', 0, -(i - 1) * ROW)
	row.icon = row:CreateTexture(nil, 'ARTWORK')
	row.icon:SetSize(ROW - 4, ROW - 4)
	row.icon:SetPoint('LEFT', row, 'LEFT', 2, 0)
	row.reason = row:CreateFontString(nil, 'OVERLAY', 'GameFontDisableSmall')
	row.reason:SetPoint('RIGHT', row, 'RIGHT', -4, 0)
	row.reason:SetJustifyH('RIGHT')
	row.reason:SetWordWrap(false)
	row.name = row:CreateFontString(nil, 'OVERLAY', 'GameFontHighlight')
	row.name:SetPoint('LEFT', row.icon, 'RIGHT', 5, 0)
	row.name:SetPoint('RIGHT', row.reason, 'LEFT', -8, 0)
	row.name:SetJustifyH('LEFT')
	row.name:SetWordWrap(false)
	row:SetHighlightTexture('Interface\\QuestFrame\\UI-QuestTitleHighlight', 'ADD')
	row:SetScript('OnEnter', RowEnter)
	row:SetScript('OnLeave', function() _G.GameTooltip:Hide() end)
	row:SetScript('OnClick', RowClick)
	rows[i] = row
	return row
end

local function Fill()
	if not (frame and frame:IsShown()) then return end
	local n, leftovers = 0, 0
	local function Next()
		n = n + 1
		local row = rows[n] or NewRow(n)
		row:Show()
		return row
	end
	if ns.Usable() then
		for _, g in ipairs(GROUPS) do
			local list = ns.groups[g.kind]
			if #list > 0 then
				local head = Next()
				head.entry, head.group = nil, g
				head.icon:SetTexture(g.mark)
				head.name:SetText(('|cff%s%s|r  |cff808080%d|r'):format(g.color, g.title, #list))
				head.reason:SetText('')
				for _, entry in ipairs(list) do
					local row = Next()
					local item = entry.item
					row.entry, row.group = entry, g
					row.icon:SetTexture(item.icon or QUESTION)
					row.name:SetText(item.count > 1 and ('%s |cffa0a0a0x%d|r'):format(item.name, item.count) or item.name)
					row.reason:SetText(ns.Reason(entry.verdict))
				end
				if Leftover(g) then leftovers = leftovers + #list end
			end
		end
	end
	for i = n + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(1, n * ROW))
	if not ns.Usable() then
		status:SetText(('Reading Questie\'s quests... %d%%'):format((ns.progress or 0) * 100))
	elseif leftovers > 0 then
		status:SetText('Click a leftover to pick it up, then click outside your bags to destroy it.')
	elseif not _G.LibQuestieDB then
		status:SetText('Without the QuestieDB add-on only the items your quest log names are known.')
	elseif n == 0 then
		status:SetText('Nothing in your bags belongs to a quest.')
	else
		status:SetText('')
	end
end

local function Build()
	frame = CreateFrame('Frame', 'QuestBagsFrame', _G.UIParent, _G.BackdropTemplateMixin and 'BackdropTemplate' or nil)
	frame:Hide()
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetFrameStrata('HIGH')
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag('LeftButton')
	frame:SetScript('OnDragStart', function(self) self:StartMoving() end)
	frame:SetScript('OnDragStop', function(self)
		self:StopMovingOrSizing()
		local point, _, relative, x, y = self:GetPoint(1)
		DB().point = { point, relative, x, y }
	end)
	local p = DB().point
	if type(p) == 'table' and p[1] then
		frame:SetPoint(p[1], _G.UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
	else
		frame:SetPoint('CENTER', _G.UIParent, 'CENTER', 0, 0)
	end
	if frame.SetTemplate then -- ElvUI's look
		frame:SetTemplate('Transparent')
	elseif frame.SetBackdrop then
		frame:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8x8', edgeFile = 'Interface\\Buttons\\WHITE8x8', edgeSize = 1 })
		frame:SetBackdropColor(0.06, 0.06, 0.06, 0.92)
		frame:SetBackdropBorderColor(0, 0, 0, 1)
	end

	local title = frame:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
	title:SetPoint('TOPLEFT', frame, 'TOPLEFT', 10, -9)
	title:SetText('Quest Bags')
	local close = CreateFrame('Button', nil, frame, 'UIPanelCloseButton')
	close:SetPoint('TOPRIGHT', frame, 'TOPRIGHT', 0, 0)
	close:SetScript('OnClick', function() frame:Hide() end)

	local scroll = CreateFrame('ScrollFrame', 'QuestBagsScroll', frame, 'UIPanelScrollFrameTemplate')
	scroll:SetPoint('TOPLEFT', frame, 'TOPLEFT', 8, -30)
	scroll:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', -28, 26)
	content = CreateFrame('Frame', nil, scroll)
	content:SetSize(WIDTH - 36, 1)
	scroll:SetScrollChild(content)

	status = frame:CreateFontString(nil, 'OVERLAY', 'GameFontDisableSmall')
	status:SetPoint('BOTTOMLEFT', frame, 'BOTTOMLEFT', 10, 8)
	status:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', -10, 8)
	status:SetJustifyH('LEFT')
	status:SetWordWrap(false)

	local E = type(_G.ElvUI) == 'table' and _G.ElvUI[1]
	local S = type(E) == 'table' and E.GetModule and E:GetModule('Skins', true)
	if S then -- (looks only: never worth an error)
		if S.HandleCloseButton then pcall(S.HandleCloseButton, S, close) end
		local bar = scroll.ScrollBar or _G.QuestBagsScrollScrollBar
		if bar and S.HandleScrollBar then pcall(S.HandleScrollBar, S, bar) end
	end
	if type(_G.UISpecialFrames) == 'table' then table.insert(_G.UISpecialFrames, 'QuestBagsFrame') end -- Esc closes it
end

local function Toggle()
	if not frame then Build() end
	if frame:IsShown() then
		frame:Hide()
		return
	end
	frame:Show()
	ns.Start()
	Update()
end

----------------------------------------------------------------------------- chat
-- One line for the leftovers not yet mentioned since they came into the bags.
local told = {}
local function Notice(groups)
	local fresh, carried = {}, {}
	for _, kind in ipairs({ 'done', 'open' }) do
		for _, entry in ipairs(groups[kind]) do
			local item = entry.item
			carried[item.id] = true
			if not told[item.id] then fresh[#fresh + 1] = item.link or item.name end
		end
	end
	for id in pairs(told) do
		if not carried[id] then told[id] = nil end
	end
	for id in pairs(carried) do told[id] = true end
	if #fresh == 0 or DB().chat == false then return end
	local names = table.concat(fresh, ', ', 1, math.min(#fresh, MOST))
	if #fresh > MOST then names = ('%s and %d more'):format(names, #fresh - MOST) end
	print(('%s%s %s for any quest in your log and can be deleted. /questbags'):format(PREFIX, names,
		#fresh == 1 and 'isn\'t' or 'aren\'t'))
end

----------------------------------------------------------------------------- Baganator
local marks = false
local function Marks()
	local api = type(_G.Baganator) == 'table' and _G.Baganator.API
	if marks or not (type(api) == 'table' and api.RegisterCornerWidget) then return end
	marks = pcall(api.RegisterCornerWidget, 'Quest Bags', 'questbags', function(mark, details)
		local v = type(details) == 'table' and ns.Verdict(details.itemID)
		if not v then return false end
		mark:SetTexture(BY_KIND[v.kind].mark)
		return true
	end, function(button)
		local mark = button:CreateTexture(nil, 'OVERLAY')
		mark:SetSize(14, 14)
		return mark
	end, { corner = 'top_right', priority = 1 })
end

----------------------------------------------------------------------------- keeping up
function Update()
	if not ns.Usable() then
		Fill()
		return
	end
	local groups, changed = ns.Refresh()
	Notice(groups)
	Fill()
	local api = marks and _G.Baganator.API
	if changed and api and api.RequestItemButtonsRefresh then api.RequestItemButtonsRefresh() end
end
ns.onReady = Update
ns.onProgress = Fill

local pending = false
local function Soon()
	if pending then return end
	pending = true
	C_Timer.After(SOON, function()
		pending = false
		Update()
	end)
end

local entered = false
local events = CreateFrame('Frame')
for _, event in ipairs({ 'PLAYER_ENTERING_WORLD', 'ADDON_LOADED', 'BAG_UPDATE_DELAYED', 'QUEST_LOG_UPDATE',
	'QUEST_ACCEPTED', 'QUEST_REMOVED', 'QUEST_TURNED_IN' }) do
	events:RegisterEvent(event)
end
events:SetScript('OnEvent', function(_, event)
	if event == 'ADDON_LOADED' then
		Marks() -- (Baganator after us)
		return
	end
	if event == 'PLAYER_ENTERING_WORLD' and not entered then
		entered = true
		C_Timer.After(2, ns.Start)
	end
	Soon()
end)
Marks()

_G.SLASH_QUESTBAGS1, _G.SLASH_QUESTBAGS2 = '/questbags', '/qbags'
_G.SlashCmdList.QUESTBAGS = function(msg)
	msg = (msg or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
	if msg == 'chat' then
		local on = DB().chat == false
		DB().chat = on
		print(PREFIX .. (on and 'chat lines on.' or 'chat lines off.'))
	elseif msg == '' then
		Toggle()
	else
		print(PREFIX .. '/questbags shows or hides the list; /questbags chat turns the chat line on or off.')
	end
end
