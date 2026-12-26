-- Choose bank items to add to a tag

local Config = require("resources/core/config")
local Text = require("resources/core/text")
local debugLog = require("resources/core/debug_log").Write

local SelectMode = {}
SelectMode.__index = SelectMode

local PULSE_EVENT = Config.PLUGIN_REF .. "_select_pulse"
local PULSE_PERIOD = 100

-- Prepare a session for choosing bank items
function SelectMode.new(app)
    return setmetatable({ app = app, session = nil, pulseTicks = 0 }, SelectMode)
end

-- Return the tag select mode is filling, or nil
function SelectMode:Tag()
    return self.session ~= nil and self.session.tag or nil
end

-- Prefer removing an unsorted copy before changing the arranged layout.
function SelectMode:SelectedSlot(objectID)
    local items = self.app.store:GetTaggedItems(self:Tag())
    for index = #items, 1, -1 do
        if items[index].objectID == objectID then return items[index].layoutKey end
    end
    return nil
end

-- Describe what clicking this item will do.
function SelectMode:Label(objectID)
    local action = self:SelectedSlot(objectID) ~= nil and "Remove from " or "Add to "
    return action .. Text.plain(Text.titleCase(self.app.store:GetTagName(self.session.tag)))
end

-- Start or stop choosing items for a tag
function SelectMode:Toggle(tag)
    if self:Tag() == tag then return self:Stop() end
    return self:Start(tag)
end

-- Start choosing items in the normal bank view
function SelectMode:Start(tag)
    local app = self.app
    local ext = app.ext
    if ext == nil or app.store.data.tags[tag] == nil then return false end
    if app.CancelPendingRestore ~= nil then app:CancelPendingRestore() end
    local wasOpen = ext:IsOpen()
    if wasOpen and not ext:Close() then return false end
    if wasOpen then app.restoreTag = nil end
    self.session = { tag = tag }
    app.nativeItems:Refresh()
    app:ShowStatus(nil)
    self:StartPulse()
    app.tab:Refresh()
    debugLog("Bank Tags selecting items for ", tag)
    return true
end

-- Toggle one copy, keeping deliberate duplicate placements available elsewhere.
function SelectMode:Picked(session, objectID)
    if self.session ~= session then return end
    local layoutKey = self:SelectedSlot(objectID)
    if layoutKey ~= nil then
        if self.app:RemoveFromTag(session.tag, layoutKey) then self.app:ShowStatus(nil) end
    else
        self.app:AddItemToTag(session.tag, objectID)
    end
end

-- End select mode now
function SelectMode:Stop()
    if self.session == nil then return false end
    self.session = nil
    self.app.nativeItems:RestoreHighlights()
    self:StopPulse()
    self.app.tab:Refresh()
    return true
end

-- Drop the session without redrawing the Tags tab
function SelectMode:Forget()
    self.session = nil
    self.app.nativeItems:RestoreHighlights()
    self:StopPulse()
end

-- Keep choosing items after a tag is renamed
function SelectMode:Rename(oldTag, newTag)
    if self:Tag() == oldTag then self.session.tag = newTag end
end

-- Pulse the tag's row while the session runs
function SelectMode:StartPulse()
    self:StopPulse()
    Event.Logic.Subscribe(PULSE_EVENT, function() self:Pulse() end)
end

-- Stop pulsing and restore the row
function SelectMode:StopPulse()
    Event.Logic.Unsubscribe(PULSE_EVENT)
    self.pulseTicks = 0
    self:SetRowAlpha(1, 1)
end

-- Advance the pulse one tick
function SelectMode:Pulse()
    self.pulseTicks = self.pulseTicks + 1
    local phase = (self.pulseTicks % PULSE_PERIOD) / PULSE_PERIOD
    local wave = 0.5 - 0.5 * math.cos(phase * math.pi * 2)
    self:SetRowAlpha(0.62 + wave * 0.38, 0.4 + wave * 0.6)
end

-- Set the selected row's fill and frame opacity
function SelectMode:SetRowAlpha(backgroundAlpha, borderAlpha)
    local row = self.session ~= nil and self.app.tab:RowFor(self.session.tag) or nil
    if row == nil then return end
    if row.background ~= nil then row.background.alpha = backgroundAlpha end
    for _, edge in ipairs(row.selectionFrame or {}) do edge.alpha = borderAlpha end
end

return SelectMode
