-- TemplarBarrier 0.5.0
-- Minimal draggable toggle button + Enterprise barrier-reset sequence.

local TB_LAYER = 0
local TB_LINE = 2
local enabled = false
local button = nil
local shardBlocked = false
local eventNoticeSent = false
local resetBusy = false
local errorNoticeSent = false
local eventCount = 0

local function chat(message)
    message = tostring(message or "")

    -- Use the same helper the original Enterprise addon used when available.
    if type(LogToChat) == "function" then
        local ok = pcall(LogToChat, message)
        if ok then return true end
    end

    local ok = pcall(function()
        local text = common.CreateValuedText()
        text:SetFormat(userMods.ToWString(
            "<html fontname='AllodsSystem' shadow='1'><rs class='color'><r name='addon'/><r name='text'/></rs></html>"
        ))
        local container
        if stateMainForm then
            local w = stateMainForm:GetChildUnchecked("Chat", false)
            if w then
                container = w:GetChildUnchecked("Chat", true)
            else
                container = stateMainForm:GetChildUnchecked("Chat", true)
            end
            if not container then
                local log = stateMainForm:GetChildUnchecked("ChatLog", false)
                if log then container = log:GetChildUnchecked("Container", true) end
            end
        end
        if not container or not container.PushFrontValuedText then
            error("system chat container unavailable")
        end
        text:ClearValues()
        text:SetClassVal("color", "LogColorYellow")
        text:SetVal("addon", userMods.ToWString(tostring(common.GetAddonName()) .. ": "))
        text:SetVal("text", userMods.ToWString(message))
        container:PushFrontValuedText(text)
    end)
    return ok
end

local function updateButtonLabel()
    if not button then return end
    pcall(function() button:SetVal("button_label", userMods.ToWString("B")) end)
end

local function onButtonToggle()
    if DnD and DnD.IsDragging and DnD.IsDragging() then return end

    if shardBlocked then
        chat("ERROR: reset is disabled on this shard by the original Enterprise guard")
        return
    end

    enabled = not enabled
    eventNoticeSent = false
    errorNoticeSent = false
    eventCount = 0
    updateButtonLabel()
    chat(enabled and "BARRIER RESET: ON" or "BARRIER RESET: OFF")
end

local function reportErrorOnce(text)
    if errorNoticeSent then return end
    errorNoticeSent = true
    chat("RESET ERROR: " .. tostring(text))
end

local function barrierSnapshot(label)
    local ok, barriers = pcall(avatar.GetBarriersInfo)
    if not ok then
        chat("DIAG: " .. label .. " GetBarriersInfo failed: " .. tostring(barriers))
        return nil
    end
    if type(barriers) ~= "table" then
        chat("DIAG: " .. label .. " barriers=" .. tostring(barriers) .. " (not a table)")
        return nil
    end

    local count = 0
    for index, barrier in pairs(barriers) do
        count = count + 1
        if type(barrier) == "table" then
            chat("DIAG: " .. label .. " barrier[" .. tostring(index) .. "] damage="
                .. tostring(barrier.damage) .. " remainingTimeMs=" .. tostring(barrier.remainingTimeMs))
        else
            chat("DIAG: " .. label .. " barrier[" .. tostring(index) .. "]=" .. tostring(barrier))
        end
    end
    if count == 0 then
        chat("DIAG: " .. label .. " no barriers returned")
    end
    return count
end

local function callResetApi(stepName, fn, ...)
    if type(fn) ~= "function" then
        chat("DIAG: " .. stepName .. " unavailable")
        reportErrorOnce(stepName .. " is unavailable")
        return false
    end
    local ok, result = pcall(fn, ...)
    chat("DIAG: " .. stepName .. " pcall=" .. tostring(ok) .. " return=" .. tostring(result))
    if not ok then
        reportErrorOnce(stepName .. " failed: " .. tostring(result))
        return false
    end
    return true
end

-- The exact sequence from Siarh/Enterprise GoodScript.lua is intentionally kept.
local function onBarriersChanged()
    if not enabled or resetBusy then return end
    resetBusy = true
    eventCount = eventCount + 1

    if not eventNoticeSent then
        eventNoticeSent = true
        chat("DIAG: EVENT_AVATAR_BARRIERS_CHANGED received")
    end

    local infoOK, talentInfo = pcall(avatar.GetBaseTalentInfo, TB_LAYER, TB_LINE)
    if not infoOK then
        reportErrorOnce("GetBaseTalentInfo failed: " .. tostring(talentInfo))
        resetBusy = false
        return
    end
    if not talentInfo then
        reportErrorOnce("GetBaseTalentInfo returned no talent info")
        resetBusy = false
        return
    end

    local rankOK, currentRank = pcall(function() return talentInfo.currentRank end)
    if not rankOK or currentRank == nil then
        reportErrorOnce("talent currentRank is unavailable")
        resetBusy = false
        return
    end

    if eventCount == 1 then
        chat("DIAG: talent 0/2 currentRank=" .. tostring(currentRank))
    end

    chat("DIAG: barrier snapshot BEFORE reset")
    barrierSnapshot("BEFORE")

    local ok
    if currentRank > 0 then
        ok = callResetApi("StoreBaseTalent #1", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
            and callResetApi("ClearStoredTalents", avatar.ClearStoredTalents)
            and callResetApi("StoreBaseTalent #2", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
            and callResetApi("ApplyStoredTalents", avatar.ApplyStoredTalents)
    else
        ok = callResetApi("StoreBaseTalent #1", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
            and callResetApi("ApplyStoredTalents", avatar.ApplyStoredTalents)
            and callResetApi("StoreBaseTalent #2", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
            and callResetApi("ClearStoredTalents", avatar.ClearStoredTalents)
    end

    if ok then
        chat("DIAG: barrier snapshot AFTER reset (immediate)")
        barrierSnapshot("AFTER")
        if eventCount == 1 then
            chat("DIAG: reset API calls returned without Lua errors; barrier values above are the actual check")
        end
    end
    resetBusy = false
end

local function onAvatarCreated()
    local ok, className = pcall(avatar.GetClass)
    if not ok or not className then return end

    if className == "PALADIN" then
        if button then
            pcall(function() button:Show(true) end)
            if DnD and DnD.Register then pcall(DnD.Register, button, true) end
        end
    else
        enabled = false
        updateButtonLabel()
        if button then pcall(function() button:Show(false) end) end
    end
end

local function init()
    enabled = false

    local shardOK, shardName = pcall(mission.GetShardName)
    if shardOK and (shardName == "Legendary" or shardName == "Revolution") then
        shardBlocked = true
    end

    local eventOK, eventError = pcall(common.RegisterEventHandler,
        onBarriersChanged, "EVENT_AVATAR_BARRIERS_CHANGED")
    if not eventOK then
        chat("INIT ERROR: cannot register barrier event: " .. tostring(eventError))
    end

    pcall(common.RegisterEventHandler, onAvatarCreated, "EVENT_AVATAR_CREATED")

    local buttonOK, buttonError = pcall(function()
        if not mainForm then error("mainForm is nil") end
        button = mainForm:GetChildChecked("TBButton", false)
        if not button then error("TBButton widget not found") end
        common.RegisterReactionHandler(onButtonToggle, "TB_TOGGLE")
        if not DnD or not DnD.Init then error("drag-and-drop library did not load") end
        DnD.Init(button, button, true)
        updateButtonLabel()
    end)

    if not buttonOK then
        chat("INIT ERROR: button setup failed: " .. tostring(buttonError))
    else
        chat("LOADED: movable B button ready; starts OFF")
    end

    local avatarOK, avatarExists = pcall(avatar.IsExist)
    if avatarOK and avatarExists then onAvatarCreated() end
end

init()
