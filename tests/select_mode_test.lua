-- Selection clicks toggle a copy; explicit duplicate placement remains supported.
local suite = { tests = {} }

function suite.setup()
    require("tests/app_fixture")()
    for _, name in ipairs({ "core/config", "tags/tag_store", "sidebar/select_mode",
        "sidebar/tag_menus", "tags/native_items" }) do
        package.loaded["resources/" .. name] = nil
    end
    -- Reuse the bank, inventory, and worn-equipment component stubs.
    require("tests/native_items_test").setup()
    local values = {}
    PersistentDB = {
        GetString = function(_, key) return values[key] end,
        SetString = function(_, key, value)
            if rejectSave then error("save rejected") end
            values[key] = value
            return true
        end,
    }
    store = require("resources/tags/tag_store").new()
    local ok
    ok, tag = store:CreateTag("Gear")
    assert(ok)
    app.store = store
    app.tab.RowFor = function() return nil end
    app.windows = { StoreChanged = function() end }
    app.select = require("resources/sidebar/select_mode").new(app)
    app.nativeItems = require("resources/tags/native_items").new(app)
    MiniMenuActionType = { CANCEL = 0 }
    pendingTick = nil
    Event = { Logic = {
        Subscribe = function(_, callback) pendingTick = callback end,
        Unsubscribe = function() end,
    } }
    menus = require("resources/sidebar/tag_menus").new(app)
    assert(app.select:Start(tag))
    function click(objectID)
        local menu = { entries = { { actionType = 1, fullText = "Use" } }, entryCount = 1 }
        function menu:Add(text, callback)
            table.insert(self.entries, 1, { actionType = 1, fullText = text, callback = callback })
            self.entryCount = #self.entries
        end
        function menu:Swap(a, b) self.entries[a], self.entries[b] = self.entries[b], self.entries[a] end
        menus:AddItemEntries(menu, { objectID = objectID })
        local entry = menu.entries[menu.entryCount]
        assert(entry.callback, "selection must be the default menu action")
        entry.callback()
        return entry.fullText
    end
    function flush()
        local callback = pendingTick
        pendingTick = nil
        assert(callback)
        callback()
    end
end

suite.tests.repeated_clicks_toggle_and_refresh_all_panels = function()
    for index = 1, 6 do
        local label = click(42)
        assert(label == (index % 2 == 1 and "Add to Gear Item" or "Remove from Gear Item"))
        flush()
        local count = index % 2
        assert(#store:GetTaggedItems(tag) == count)
        for _, item in ipairs({ bankItem, inventoryItem, wornItem }) do
            assert(item.outlineWidth == count * 2)
        end
        local reloaded = require("resources/tags/tag_store").new()
        assert(#reloaded:GetTaggedItems(tag) == count)
    end
end

suite.tests.remove_unsorted_copy_before_positioned_copy = function()
    store:SetLayoutPlacement(false)
    assert(app:AddItemToTag(tag, 42))
    local arranged = store:GetTaggedItems(tag)[1].layoutKey
    store:SetLayoutPlacement(true)
    assert(app:AddItemToTag(tag, 42))
    assert(app:AddItemToTag(tag, 99))
    assert(app:AddItemToTag(tag, 42))
    assert(#store:GetTaggedItems(tag) == 4, "explicit additions must still support duplicates")
    click(42); flush()
    assert(#store:GetTaggedItems(tag) == 3 and #store.data.tags[tag].unsorted == 2)
    click(42); flush()
    local remaining = store:GetTaggedItems(tag)
    assert(#remaining == 2 and remaining[1].layoutKey == arranged and remaining[2].objectID == 99)
    click(42); flush()
    assert(#store:GetTaggedItems(tag) == 1 and store:GetTaggedItems(tag)[1].objectID == 99)
end

suite.tests.failed_save_keeps_membership_and_outlines = function()
    click(42); flush()
    local before = store.data
    rejectSave = true
    click(42); flush()
    assert(store.data == before and #store:GetTaggedItems(tag) == 1)
    assert(bankItem.outlineWidth == 2 and app.status:find("save rejected", 1, true))
    rejectSave = false
    click(42); flush()
    assert(#store:GetTaggedItems(tag) == 0 and app.status == nil and bankItem.outlineWidth == 0)
    rejectSave = true
    click(42); flush()
    assert(#store:GetTaggedItems(tag) == 0 and bankItem.outlineWidth == 0 and app.status ~= nil)
end

suite.tests.queued_clicks_recheck_membership_and_ignore_old_sessions = function()
    click(42)
    click(42)
    flush()
    assert(#store:GetTaggedItems(tag) == 0)
    click(42)
    app.select:Stop()
    assert(app.select:Start(tag))
    flush()
    assert(#store:GetTaggedItems(tag) == 0, "old session callbacks must be ignored")
end

return suite
