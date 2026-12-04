-- Minimal drag-and-drop helper based on the working LibDnD used by Enterprise.
-- Supports one movable widget and persists its placement in the addon config.
Global("DnD", {})

function DnD.Init(wtMovable, wtReacting, fUseCfg)
    if type(wtMovable) ~= "userdata" then return end
    wtReacting = wtReacting or wtMovable

    if not DnD.Widgets then
        DnD.Widgets = {}
        DnD.Screen = widgetsSystem:GetPosConverterParams()
        common.RegisterEventHandler(DnD.OnPickAttempt, "EVENT_DND_PICK_ATTEMPT")
        common.RegisterEventHandler(DnD.OnResolutionChanged, "EVENT_POS_CONVERTER_CHANGED")
    end

    local id = 300200 + common.RequestIntegerByInstanceId(wtReacting:GetInstanceId())
    DnD.Widgets[id] = {
        wtMovable = wtMovable,
        wtReacting = wtReacting,
        fUseCfg = fUseCfg and true or false,
        Enabled = true
    }

    local initial = wtMovable:GetPlacementPlain()
    if fUseCfg then
        local cfg = userMods.GetGlobalConfigSection(common.GetAddonName())
        local saved = cfg and cfg["TemplarBarrier.ButtonPlacement"]
        if saved then
            initial.posX = saved.posX or initial.posX
            initial.posY = saved.posY or initial.posY
            initial.highPosX = saved.highPosX or initial.highPosX
            initial.highPosY = saved.highPosY or initial.highPosY
            wtMovable:SetPlacementPlain(initial)
        end
    end

    DnD.Widgets[id].Initial = {
        X = initial.posX, Y = initial.posY,
        HX = initial.highPosX, HY = initial.highPosY
    }
    DnD.Widgets[id].Id = id

    local mt = getmetatable(wtReacting)
    if mt and not mt._TBShow then
        mt._TBShow = mt.Show
        mt.Show = function(self, show)
            self:_TBShow(show)
            DnD.Register(self, show)
        end
    end

    DnD.Register(wtReacting, true)
end

function DnD.IsDragging()
    return DnD.Dragging ~= nil
end

function DnD.GetWidgetID(wtWidget)
    if not DnD.Widgets or not wtWidget then return nil end
    local widgetId = wtWidget:GetInstanceId()
    for id, w in pairs(DnD.Widgets) do
        if w.wtReacting:GetInstanceId() == widgetId or w.wtMovable:GetInstanceId() == widgetId then
            return id
        end
    end
    return nil
end

function DnD.Register(wtWidget, enable)
    if not DnD.Widgets then return end
    local id = DnD.GetWidgetID(wtWidget)
    if not id then return end
    local w = DnD.Widgets[id]
    if enable and w.Enabled and w.wtReacting:IsVisible() then
        mission.DNDRegister(w.wtReacting, id, true)
    elseif not enable then
        if DnD.Dragging == id then
            mission.DNDCancelDrag()
            DnD.OnDragCancelled()
        end
        mission.DNDUnregister(w.wtReacting)
    end
end

function DnD.OnPickAttempt(params)
    local id = params and params.srcId
    local w = DnD.Widgets and DnD.Widgets[id]
    if not w or not w.Enabled then return end

    DnD.Place = w.wtMovable:GetPlacementPlain()
    DnD.Reset = w.wtMovable:GetPlacementPlain()
    DnD.Cursor = { X = params.posX, Y = params.posY }
    DnD.Screen = widgetsSystem:GetPosConverterParams()
    common.SetCursor("drag")
    DnD.Dragging = id
    common.RegisterEventHandler(DnD.OnDragTo, "EVENT_DND_DRAG_TO")
    common.RegisterEventHandler(DnD.OnDropAttempt, "EVENT_DND_DROP_ATTEMPT")
    common.RegisterEventHandler(DnD.OnDragCancelled, "EVENT_DND_DRAG_CANCELLED")
    mission.DNDConfirmPickAttempt()
end

function DnD.OnDragTo(params)
    if not DnD.Dragging or not params then return end
    local w = DnD.Widgets[DnD.Dragging]
    if not w then return end

    local dx = (params.posX - DnD.Cursor.X) * DnD.Screen.fullVirtualSizeX / DnD.Screen.realSizeX
    local dy = (params.posY - DnD.Cursor.Y) * DnD.Screen.fullVirtualSizeY / DnD.Screen.realSizeY
    local place = DnD.Place
    place.posX = math.floor(DnD.Reset.posX + dx)
    place.posY = math.floor(DnD.Reset.posY + dy)
    place.highPosX = math.floor(DnD.Reset.highPosX - dx)
    place.highPosY = math.floor(DnD.Reset.highPosY - dy)

    local maxX = math.max(0, DnD.Screen.fullVirtualSizeX - (place.sizeX or 0))
    local maxY = math.max(0, DnD.Screen.fullVirtualSizeY - (place.sizeY or 0))
    place.posX = math.max(0, math.min(maxX, place.posX))
    place.posY = math.max(0, math.min(maxY, place.posY))

    w.wtMovable:SetPlacementPlain(place)
    common.SetCursor("drag")
end

function DnD.OnDropAttempt()
    DnD.StopDragging(true)
end

function DnD.OnDragCancelled()
    DnD.StopDragging(false)
end

function DnD.StopDragging(success)
    if not DnD.Dragging then return end
    local id = DnD.Dragging
    local w = DnD.Widgets[id]

    common.UnRegisterEventHandler(DnD.OnDragTo, "EVENT_DND_DRAG_TO")
    common.UnRegisterEventHandler(DnD.OnDropAttempt, "EVENT_DND_DROP_ATTEMPT")
    common.UnRegisterEventHandler(DnD.OnDragCancelled, "EVENT_DND_DRAG_CANCELLED")

    if success and w and w.fUseCfg then
        mission.DNDConfirmDropAttempt()
        local place = w.wtMovable:GetPlacementPlain()
        local cfg = userMods.GetGlobalConfigSection(common.GetAddonName()) or {}
        cfg["TemplarBarrier.ButtonPlacement"] = {
            posX = place.posX, posY = place.posY,
            highPosX = place.highPosX, highPosY = place.highPosY
        }
        userMods.SetGlobalConfigSection(common.GetAddonName(), cfg)
        w.Initial = { X = place.posX, Y = place.posY, HX = place.highPosX, HY = place.highPosY }
    elseif not success and w then
        w.wtMovable:SetPlacementPlain(DnD.Reset)
    elseif success then
        mission.DNDConfirmDropAttempt()
    end

    DnD.Place = nil
    DnD.Reset = nil
    DnD.Cursor = nil
    DnD.Dragging = nil
    common.SetCursor("default")
end

function DnD.OnResolutionChanged()
    if DnD.Dragging then
        mission.DNDCancelDrag()
        DnD.OnDragCancelled()
    end
    DnD.Screen = widgetsSystem:GetPosConverterParams()
end
