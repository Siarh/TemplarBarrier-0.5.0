-- TemplarBarrier 0.5.0 TEST BUILD
-- One-shot probe of talent rebuild behavior and barrier state.

local TB_LAYER = 0
local TB_LINE = 2
local enabled = false
local button = nil
local shardBlocked = false
local resetBusy = false
local testWindowOpen = false
local talentChangedDuringTest = false
local talentEventSnapshot = nil
local talentBefore = nil
local barriersBefore = nil
local apiResults = nil
local testWaitTicks = 0
local secondTimerRegistered = false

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
        chat("TB TEST: disabled on this shard by the original Enterprise guard")
        return
    end

    enabled = not enabled
    updateButtonLabel()
    chat(enabled and "TALENT TEST ARMED: ON (next barrier change runs one test)" or "TALENT TEST: OFF")
end

local function callApiStatus(stepName, fn, ...)
    if type(fn) ~= "function" then
        return stepName .. "=MISSING"
    end

    local ok, result = pcall(fn, ...)
    if not ok then
        return stepName .. "=ERROR(" .. tostring(result) .. ")"
    end
    return stepName .. "=OK"
end

local function readTalentState()
    local ok, info = pcall(avatar.GetBaseTalentInfo, TB_LAYER, TB_LINE)
    if not ok then
        return { error = tostring(info) }
    end
    if type(info) ~= "table" then
        return { missing = true }
    end

    local canUpdateApi = "MISSING"
    if type(avatar.CanUpdateBaseTalent) == "function" then
        local canOK, canValue = pcall(avatar.CanUpdateBaseTalent, TB_LAYER, TB_LINE)
        if canOK then
            canUpdateApi = tostring(canValue)
        else
            canUpdateApi = "ERROR(" .. tostring(canValue) .. ")"
        end
    end

    return {
        currentRank = info.currentRank,
        nextRank = info.nextRank,
        isLearned = info.isLearned,
        canUpdate = info.canUpdate,
        isEmpty = info.isEmpty,
        canUpdateApi = canUpdateApi
    }
end

local function describeTalent(state)
    if state.error then return "error=" .. state.error end
    if state.missing then return "talent=nil" end

    return "rank=" .. tostring(state.currentRank)
        .. " next=" .. tostring(state.nextRank)
        .. " learned=" .. tostring(state.isLearned)
        .. " canUpdate(field)=" .. tostring(state.canUpdate)
        .. " canUpdate(API)=" .. tostring(state.canUpdateApi)
        .. " empty=" .. tostring(state.isEmpty)
end

local function readBarrierState()
    local ok, barriers = pcall(avatar.GetBarriersInfo)
    if not ok then return "ERROR(" .. tostring(barriers) .. ")" end
    if type(barriers) ~= "table" then return "unavailable" end

    local entries = {}
    for index, barrier in pairs(barriers) do
        if type(barrier) == "table" then
            entries[#entries + 1] = tostring(index) .. ":"
                .. tostring(barrier.damage) .. "/"
                .. tostring(barrier.remainingTimeMs)
        end
    end
    table.sort(entries)

    if #entries == 0 then return "none" end
    return table.concat(entries, ",")
end

local function onTalentsChanged()
    if not testWindowOpen then return end
    talentChangedDuringTest = true
    talentEventSnapshot = readTalentState()
end

-- Test build: run the legacy talent sequence once after the next barrier change.
-- Wait for a delayed talent event and delayed server state update before reporting.
local function finishTalentProbe()
    testWindowOpen = false

    local talentAfter = readTalentState()
    local barriersAfter = readBarrierState()

    local eventSummary = "not received within delayed test window"
    if talentChangedDuringTest then
        eventSummary = "received; " .. describeTalent(talentEventSnapshot)
    end

    chat("TB TEST API: " .. table.concat(apiResults, ", "))
    chat("TB TEST TALENT: before{" .. describeTalent(talentBefore)
        .. "} | EVENT_TALENTS_CHANGED{" .. eventSummary
        .. "} | after{" .. describeTalent(talentAfter) .. "}")
    chat("TB TEST BARRIERS: before{" .. barriersBefore
        .. "} | after{" .. barriersAfter .. "}")
    chat("TB TEST COMPLETE: delayed readback finished; B is OFF")

    resetBusy = false
end

local function onSecondTimer()
    if not testWindowOpen or testWaitTicks <= 0 then return end

    testWaitTicks = testWaitTicks - 1
    if testWaitTicks <= 0 then
        finishTalentProbe()
    end
end

local function onBarriersChanged()
    if not enabled or resetBusy then return end
    resetBusy = true
    enabled = false
    updateButtonLabel()

    talentBefore = readTalentState()
    barriersBefore = readBarrierState()

    if talentBefore.error or talentBefore.missing or talentBefore.currentRank == nil then
        chat("TB TEST ABORTED: cannot read talent " .. TB_LAYER .. "/" .. TB_LINE
            .. " (" .. describeTalent(talentBefore) .. ")")
        chat("TB TEST BARRIERS: before=" .. barriersBefore)
        resetBusy = false
        return
    end

    -- Do not apply the stored talent if it could legally gain another rank.
    -- That could spend a talent point and alter the player's build.
    if talentBefore.isLearned ~= true
        or talentBefore.nextRank ~= nil
        or talentBefore.canUpdate ~= false
        or talentBefore.canUpdateApi ~= "false" then
        chat("TB TEST SAFE SKIP: talent may still be upgradeable; ApplyStoredTalents was NOT called")
        chat("TB TEST TALENT: current{" .. describeTalent(talentBefore) .. "}")
        chat("TB TEST BARRIERS: current{" .. barriersBefore .. "}")
        chat("TB TEST COMPLETE: B is OFF; no talent changes were attempted")
        resetBusy = false
        return
    end

    if not secondTimerRegistered then
        chat("TB TEST ABORTED: EVENT_SECOND_TIMER is unavailable; talent calls were NOT executed")
        chat("TB TEST TALENT: current{" .. describeTalent(talentBefore) .. "}")
        chat("TB TEST BARRIERS: current{" .. barriersBefore .. "}")
        resetBusy = false
        return
    end

    talentChangedDuringTest = false
    talentEventSnapshot = nil
    testWindowOpen = true

    apiResults = {}
    if talentBefore.currentRank > 0 then
        apiResults[#apiResults + 1] = callApiStatus(
            "Store#1", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
        apiResults[#apiResults + 1] = callApiStatus(
            "Clear", avatar.ClearStoredTalents)
        apiResults[#apiResults + 1] = callApiStatus(
            "Store#2", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
        apiResults[#apiResults + 1] = callApiStatus(
            "Apply", avatar.ApplyStoredTalents)
    else
        apiResults[#apiResults + 1] = callApiStatus(
            "Store#1", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
        apiResults[#apiResults + 1] = callApiStatus(
            "Apply", avatar.ApplyStoredTalents)
        apiResults[#apiResults + 1] = callApiStatus(
            "Store#2", avatar.StoreBaseTalent, TB_LAYER, TB_LINE)
        apiResults[#apiResults + 1] = callApiStatus(
            "Clear", avatar.ClearStoredTalents)
    end

    -- EVENT_SECOND_TIMER is available on older clients where common.DelayedCall
    -- is not exposed. Wait for two one-second ticks before reading state again.
    testWaitTicks = 2
    chat("TB TEST: waiting for 2 EVENT_SECOND_TIMER ticks")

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

    local talentEventOK, talentEventError = pcall(common.RegisterEventHandler,
        onTalentsChanged, "EVENT_TALENTS_CHANGED")
    if not talentEventOK then
        chat("TB TEST INIT: cannot register EVENT_TALENTS_CHANGED: " .. tostring(talentEventError))
    end

    local secondTimerOK, secondTimerError = pcall(common.RegisterEventHandler,
        onSecondTimer, "EVENT_SECOND_TIMER")
    secondTimerRegistered = secondTimerOK
    if not secondTimerOK then
        chat("TB TEST INIT: cannot register EVENT_SECOND_TIMER: " .. tostring(secondTimerError))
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
        chat("TB TEST BUILD LOADED: movable B button ready; starts OFF")
    end

    local avatarOK, avatarExists = pcall(avatar.IsExist)
    if avatarOK and avatarExists then onAvatarCreated() end
end

init()
