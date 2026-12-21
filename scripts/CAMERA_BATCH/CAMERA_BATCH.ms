/*
================================================================================
  Corona Auto Tech & Batch Manager v1.1 (3ds Max + Chaos Corona 14)
  Разработано в Google Antigravity:
  1. По-комнатное включение/отключение камер в Batch Render (галочки [Вкл] по строкам)
     + кнопки «Вкл все» и «Выкл все»
  2. Полное удаление камер из списка И из Batch Render (с запросом на удаление ноды из 3D-сцены)
     + живое обновление окна Batch Render
  3. Пресеты постобработки Corona (.conf) для камер:
     - Загрузка .conf (например, 1Postprocess.conf) и применение к выбранной камере,
       комнате или ко всем камерам сцены (colorMappingOverride = true)
     - Опция авто-применения пресета к создаваемым камерам
     - Возможность сброса пресета к глобальным настройкам Corona
  4. Ограничение максимального значения по широкой стороне кадра (при внесении камеры)
  5. Кратное масштабирование разрешения (0.5x, 0.75x, 1.0x, 1.5x, 2.0x, свой множитель)
     для чистовых рендеров во время редакции (без конфликта с п.4)
  6. Авто-генератор Tech-камер по замкнутому сплайну комнаты (обход по часовой стрелке)
     + Авто-Safe Frame во вьюпорте при входе в любую камеру
================================================================================
*/

global rol_CoronaAutoTechMgr
global g_CoronaAutoTechMgr
global fn_CoronaAutoTechCamWatch
global g_CB_FontCache = Dictionary #string
global g_CB_Regions = #()
global CBH_onTab, CBH_onCmd, CBH_onTog, CBH_onInpLost, CBH_onInpKey, CBH_onFocusIn, CBH_onFocusOut
global CBH_onRoomAct, CBH_onRoomCombo, CBH_onCamSel, CBH_onCamDbl, CBH_onGenRoom, CBH_onGenCombo, CBH_onOutCombo

try(destroyDialog rol_CoronaAutoTechMgr)catch()
try(unRegisterRedrawViewsCallback fn_CoronaAutoTechCamWatch)catch()
try(callbacks.removeScripts id:#CoronaAutoTechCamResSync)catch()

struct AutoTechRoomRow
(
    enabledInBatch = true,
    num = "",
    name = "",
    type = 1, -- 1 = "tech", 2 = "art"
    width = 1800,
    height = 1350,
    savedPrefix = "",
    savedW = 1800,
    savedH = 1350,
    splineHandle = 0,
    startWallOffset = 0, -- 0 = Верхняя стена (по часовой), 1 = Правая, 2 = Нижняя, 3 = Левая
    w1Count = 1,
    w2Count = 1,
    w3Count = 1,
    w4Count = 1
)

struct CoronaAutoTechController
(
    rows = #(),
    camListNodes = #(),
    outDir = "",
    extIdx = 2, -- 1:.jpg, 2:.png, 3:.tif, 4:.exr, 5:.cxr
    extList = #(".jpg", ".png", ".tif", ".exr", ".cxr"),
    addUnderscore = false,
    artFrame = 1,
    autoDOF = true,
    autoCamRes = true,
    lastActiveCam = undefined,
    dialogPos = unsupplied,
    scriptSourcePath = "",
    activeTab = 1,
    -- .NET UI элементы
    uiRoot = undefined,
    uiTabs = #(),
    uiTabBtns = #(),
    uiDot = undefined,
    uiStatus = undefined,
    uiCamList = undefined,
    uiEditName = undefined,
    uiEditW = undefined,
    uiEditH = undefined,
    uiEditFrame = undefined,
    uiTechRoom = undefined,
    uiWBoxes = #(),
    uiWallLbls = #(),
    uiPickSpline = undefined,
    uiShiftWall = undefined,
    uiConfPath = undefined,
    uiOutDir = undefined,
    uiRoomPanel = undefined,
    uiRoomCtrls = #(),
    uiAllInputs = #(),
    uiRpsInfo = undefined,
    uiBtnDraft = undefined,
    uiBtnFinal = undefined,
    activeRenderMode = "",
    uiTgChat = undefined,
    uiTgPass = undefined,
    uiBtnTgSendMode = undefined,
    uiBtnTgAction = undefined,
    uiBtnTgStart = undefined,
    uiBtnTgResend = undefined,
    uiBtnTgCancel = undefined,
    uiBusy = false,

    -- Рендеры в Telegram (интеграция Batch-Render Manager)
    tgSendEnabled = true,
    tgGroupByRoom = true,
    tgSendMode = 1, -- 1: Файлами (без сжатия), 2: Картинками (альбом)
    tgSendModeLabels = #("Файлами (без сжатия)", "Картинками (альбом)"),
    tgTargetChat = "",
    tgPasscode = "",
    tgSelectedAction = 1, -- 1: Ничего не делать, 2: Закрыть 3ds Max, 3: Выключить ПК (15 мин)
    tgActionLabels = #("Ничего не делать", "Закрыть 3ds Max", "Выключить ПК (15 мин)"),
    tgSaveBeforeClose = true,
    tgPhase = #idle,
    tgExpectedFiles = #(),
    tgOriginalExpectedFiles = #(),
    tgBaselineSizes = #(),
    tgBaselineTicks = #(),
    tgPreviousSizes = #(),
    tgPreviousTicks = #(),
    tgStableCounts = #(),
    tgBatchStartDate = undefined,
    tgBatchDurationSeconds = 0,
    tgMonitorStartedAt = undefined,
    tgMonitorTimeoutSeconds = 1200,
    tgLastMonitorDetails = "",

    -- Пресеты постобработки Corona (.conf)
    presetConfPath = "e:\\YandexDisk\\Загрузки\\Max\\Смежные проекты и база\\1Postprocess.conf",
    autoApplyPreset = true,

    -- Ограничение по широкой стороне (при внесении/создании)
    useMaxDim = true,
    maxDim = 1800,

    -- Кратный множитель разрешения (для чистовых рендеров во время редакции)
    resMultiplier = 1.0,

    -- Параметры Авто-генератора Tech-камер
    activeTechRowIdx = 1,
    techSplineNode = undefined,
    techRoomPoints = #(),
    techRoomCenter = [0,0,0],
    techFloorZ = 0.0,
    techWallOrder = #(),
    techStartOffset = 0,
    techWallCounts = #(1, 1, 1, 1),

    techFocalLength = 40.0,
    techSensorWidth = 36.0,
    techAxisHeightMm = 1500.0,
    techRoomHeightMm = 3000.0,
    techFramePadding = 10.0,
    techPlacementMode = 1, -- 1: Авто (Внутри / За стеной + Clip), 2: Только внутри, 3: Всегда за стеной
    techInsideClearanceMm = 100.0,
    techOutsideOffsetMm = 500.0,
    techClipMode = 1, -- 1: Авто Near Clip (для камер за стеной), 2: Выкл
    techAutoClipExtraMm = 50.0,
    techAutoWallAspect = true,

    -- Фирменный Логотип №1
    logoPath = "C:\\Users\\WORK\\.gemini\\antigravity\\brain\\308dc808-bc76-469e-a15d-9de74ffea9d1\\logo_toolbar_v1_isometric_flat_1794208074175.jpg",

    fn encodeVal v = (if v == undefined or v == "" then "<e>" else (v as string)),
    fn decodeVal v = (if v == undefined or v == "<e>" then "" else v),

    fn mmToWorld mmVal =
    (
        local res = mmVal
        try(res = units.decodeValue ((mmVal as string) + "mm"))catch()
        return res
    ),

    fn worldToMm worldVal =
    (
        local oneMm = mmToWorld 1.0
        if oneMm > 0.000001 then (worldVal / oneMm) else worldVal
    ),

    fn makePrefix numStr nameStr =
    (
        local n = trimLeft (trimRight numStr)
        local m = trimLeft (trimRight nameStr)
        m = substituteString m " " "_"
        if n != "" and m != "" then (n + "_" + m)
        else if m != "" then m
        else if n != "" then n
        else ""
    ),

    fn initEmptyRows =
    (
        local defW = if renderWidth > 0 then renderWidth else 1800
        local defH = if renderHeight > 0 then renderHeight else 1350
        rows = #(
            AutoTechRoomRow enabledInBatch:true num:"" name:"" type:1 width:defW height:defH savedPrefix:"" savedW:defW savedH:defH,
            AutoTechRoomRow enabledInBatch:true num:"" name:"" type:1 width:defW height:defH savedPrefix:"" savedW:defW savedH:defH,
            AutoTechRoomRow enabledInBatch:true num:"" name:"" type:1 width:defW height:defH savedPrefix:"" savedW:defW savedH:defH
        )
    ),

    fn saveToScene =
    (
        local str = ""
        for i = 1 to rows.count do
        (
            local r = rows[i]
            local rowStr = (if r.enabledInBatch then "1" else "0") + "~" +
                (encodeVal r.num) + "~" + (encodeVal r.name) + "~" + (r.type as string) + "~" +
                (encodeVal r.savedPrefix) + "~" + (r.width as string) + "~" + (r.height as string) + "~" +
                (r.splineHandle as string) + "~" + (r.startWallOffset as string) + "~" +
                (r.w1Count as string) + "~" + (r.w2Count as string) + "~" + (r.w3Count as string) + "~" + (r.w4Count as string)
            str += rowStr + (if i < rows.count then "|" else "")
        )
        setAppData rootNode 778810 str
        setAppData rootNode 778811 outDir

        local flagsStr = (if addUnderscore then "1" else "0") + "~" +
            (extIdx as string) + "~" +
            (artFrame as string) + "~" +
            (if autoDOF then "1" else "0") + "~" +
            (if autoCamRes then "1" else "0") + "~" +
            (techFocalLength as string) + "~" +
            (techAxisHeightMm as string) + "~" +
            (techRoomHeightMm as string) + "~" +
            (techFramePadding as string) + "~" +
            (techPlacementMode as string) + "~" +
            (techAutoClipExtraMm as string) + "~" +
            (if techAutoWallAspect then "1" else "0") + "~" +
            (if useMaxDim then "1" else "0") + "~" +
            (maxDim as string) + "~" +
            (resMultiplier as string) + "~" +
            (if autoApplyPreset then "1" else "0")
        setAppData rootNode 778813 flagsStr

        if presetConfPath != "" do
            setAppData rootNode 778814 presetConfPath
    ),

    fn loadFromScene =
    (
        if outDir == "" do outDir = getDir #renderOutput

        local savedDir = getAppData rootNode 778811
        if savedDir != undefined and savedDir != "" do outDir = savedDir

        local savedConf = getAppData rootNode 778814
        if savedConf != undefined and savedConf != "" and (doesFileExist savedConf) do
            presetConfPath = savedConf

        local savedFlags = getAppData rootNode 778813
        if savedFlags != undefined and savedFlags != "" do
        (
            local fp = filterString savedFlags "~"
            if fp.count >= 1 do addUnderscore = (fp[1] == "1")
            if fp.count >= 2 and (fp[2] as integer) != undefined do extIdx = (fp[2] as integer)
            if fp.count >= 3 and (fp[3] as integer) != undefined do artFrame = (fp[3] as integer)
            if fp.count >= 4 do autoDOF = (fp[4] == "1")
            if fp.count >= 5 do autoCamRes = (fp[5] == "1")
            if fp.count >= 6 and (fp[6] as float) != undefined do techFocalLength = (fp[6] as float)
            if fp.count >= 7 and (fp[7] as float) != undefined do techAxisHeightMm = (fp[7] as float)
            if fp.count >= 8 and (fp[8] as float) != undefined do techRoomHeightMm = (fp[8] as float)
            if fp.count >= 9 and (fp[9] as float) != undefined do techFramePadding = (fp[9] as float)
            if fp.count >= 10 and (fp[10] as integer) != undefined do techPlacementMode = (fp[10] as integer)
            if fp.count >= 11 and (fp[11] as float) != undefined do techAutoClipExtraMm = (fp[11] as float)
            if fp.count >= 12 do techAutoWallAspect = (fp[12] == "1")
            if fp.count >= 13 do useMaxDim = (fp[13] == "1")
            if fp.count >= 14 and (fp[14] as integer) != undefined do maxDim = (fp[14] as integer)
            if fp.count >= 15 and (fp[15] as float) != undefined do resMultiplier = (fp[15] as float)
            if fp.count >= 16 do autoApplyPreset = (fp[16] == "1")
        )

        local defW = if renderWidth > 0 then renderWidth else 1800
        local defH = if renderHeight > 0 then renderHeight else 1350

        local savedRows = getAppData rootNode 778810
        if savedRows != undefined and savedRows != "" then
        (
            rows = #()
            local rowTokens = filterString savedRows "|"
            for rt in rowTokens do
            (
                local parts = filterString rt "~"
                local rEn = true
                local offset = 0
                -- Проверяем старый или новый формат строки (с флагом активности в начале)
                if parts.count >= 13 then
                (
                    rEn = (parts[1] == "1")
                    offset = 1
                )
                local rNum = if parts.count >= (1 + offset) then (decodeVal parts[1 + offset]) else ""
                local rName = if parts.count >= (2 + offset) then (decodeVal parts[2 + offset]) else ""
                local rType = if parts.count >= (3 + offset) and (parts[3 + offset] as integer) != undefined then (parts[3 + offset] as integer) else 1
                local rSaved = if parts.count >= (4 + offset) then (decodeVal parts[4 + offset]) else (makePrefix rNum rName)
                local rW = if parts.count >= (5 + offset) and (parts[5 + offset] as integer) != undefined then (parts[5 + offset] as integer) else defW
                local rH = if parts.count >= (6 + offset) and (parts[6 + offset] as integer) != undefined then (parts[6 + offset] as integer) else defH
                local rSpH = if parts.count >= (7 + offset) and (parts[7 + offset] as integer) != undefined then (parts[7 + offset] as integer) else 0
                local rStOff = if parts.count >= (8 + offset) and (parts[8 + offset] as integer) != undefined then (parts[8 + offset] as integer) else 0
                local rw1 = if parts.count >= (9 + offset) and (parts[9 + offset] as integer) != undefined then (parts[9 + offset] as integer) else 1
                local rw2 = if parts.count >= (10 + offset) and (parts[10 + offset] as integer) != undefined then (parts[10 + offset] as integer) else 1
                local rw3 = if parts.count >= (11 + offset) and (parts[11 + offset] as integer) != undefined then (parts[11 + offset] as integer) else 1
                local rw4 = if parts.count >= (12 + offset) and (parts[12 + offset] as integer) != undefined then (parts[12 + offset] as integer) else 1

                append rows (AutoTechRoomRow enabledInBatch:rEn num:rNum name:rName type:rType width:rW height:rH savedPrefix:rSaved savedW:rW savedH:rH splineHandle:rSpH startWallOffset:rStOff w1Count:rw1 w2Count:rw2 w3Count:rw3 w4Count:rw4)
            )
            if rows.count == 0 do initEmptyRows()
        )
        else
        (
            initEmptyRows()
        )
        local rm = getAppData rootNode 778862
        activeRenderMode = if rm != undefined then rm else ""
    ),

    -- Ограничение по широкой стороне (работает ТОЛЬКО при создании/внесении камеры в скрипт)
    fn clampToMaxDimension w h =
    (
        if not useMaxDim or maxDim == undefined or maxDim <= 0 do return #(w, h)
        local curMax = if w > h then w else h
        if curMax <= maxDim do return #(w, h)

        local scaleFactor = (maxDim as float) / (curMax as float)
        local newW = ((floor (((w as float) * scaleFactor / 50.0) + 0.5)) as integer) * 50
        local newH = ((floor (((h as float) * scaleFactor / 50.0) + 0.5)) as integer) * 50
        if w >= h then (newW = maxDim) else (newH = maxDim)
        if newW < 100 do newW = 100
        if newH < 100 do newH = 100
        return #(newW, newH)
    ),

    -- Сохранение текущего разрешения и базового (для чистовых рендеров)
    fn saveResolutionToCameraNode cam w h setBase:false =
    (
        if isValidNode cam and w > 0 and h > 0 do
        (
            try(setAppData cam 778820 ((w as string) + "~" + (h as string)))catch()
            if setBase or (getAppData cam 778821 == undefined) do
            (
                try(setAppData cam 778821 ((w as string) + "~" + (h as string)))catch()
            )
        )
    ),

    fn getResolutionForCamera cam =
    (
        if not (isValidNode cam) do return undefined

        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if v.camera == cam or (stricmp v.name cam.name == 0) do
            (
                if v.width != undefined and v.height != undefined and v.width > 0 and v.height > 0 do
                    return #(v.width, v.height)
            )
        )

        local camData = getAppData cam 778820
        if camData != undefined and camData != "" do
        (
            local p = filterString camData "~"
            if p.count >= 2 and (p[1] as integer) != undefined and (p[2] as integer) != undefined do
            (
                local cw = p[1] as integer
                local ch = p[2] as integer
                if cw > 0 and ch > 0 do return #(cw, ch)
            )
        )

        for r in rows do
        (
            local pref = makePrefix r.num r.name
            if pref != "" and (matchPattern cam.name pattern:(pref + "_*") ignoreCase:true) do
            (
                if r.width > 0 and r.height > 0 do return #(r.width, r.height)
            )
        )

        return #(if renderWidth > 0 then renderWidth else 1800, if renderHeight > 0 then renderHeight else 1350)
    ),

    fn getCameraBaseResolution cam =
    (
        if not (isValidNode cam) do return undefined
        local data = getAppData cam 778821
        if data != undefined and data != "" do
        (
            local p = filterString data "~"
            if p.count >= 2 and (p[1] as integer) != undefined and (p[2] as integer) != undefined do
            (
                local bw = p[1] as integer
                local bh = p[2] as integer
                if bw > 0 and bh > 0 do return #(bw, bh)
            )
        )
        local curRes = getResolutionForCamera cam
        if curRes != undefined do
        (
            try(setAppData cam 778821 ((curRes[1] as string) + "~" + (curRes[2] as string)))catch()
        )
        return curRes
    ),

    fn getFrameForCamera cam =
    (
        if not (isValidNode cam) do return 0
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if v.camera == cam or (stricmp v.name cam.name == 0) do
            (
                if v.startFrame != undefined do
                    return ((v.startFrame as integer) / TicksPerFrame)
            )
        )
        if (findString (toLower cam.name) "_tech") != undefined then 0 else artFrame
    ),

    fn syncViewportToCameraResolution cam fromRedraw:false =
    (
        if not autoCamRes or not (isValidNode cam) do return false
        local res = getResolutionForCamera cam
        if res == undefined do return false

        local targetW = res[1]
        local targetH = res[2]
        if targetW <= 0 or targetH <= 0 do return false

        local changed = false
        if renderWidth != targetW or renderHeight != targetH do
        (
            renderWidth = targetW
            renderHeight = targetH
            changed = true
        )
        if not displaySafeFrames do
        (
            displaySafeFrames = true
            changed = true
        )

        if changed do
        (
            try(if renderSceneDialog.isOpen() do renderSceneDialog.update())catch()
            if not fromRedraw do try(redrawViews())catch()
            try(setStatus ("Вид [" + cam.name + "] -> разрешение: " + (targetW as string) + " x " + (targetH as string)) kind:#ok)catch()
        )
        return changed
    ),

    -- =========================================================================
    -- БАЗОВЫЕ УТИЛИТЫ ИМЕНОВАНИЯ, СПИСКА И BATCH RENDER (РАННЕЕ ОБЪЯВЛЕНИЕ)
    -- =========================================================================
    fn parseCameraName camName =
    (
        local parts = filterString camName "_"
        local roomNum = 9999
        local basePrefix = camName
        local isTech = 1
        local shotNum = 1

        if parts.count >= 2 do
        (
            local parsedRoom = parts[1] as integer
            if parsedRoom != undefined do roomNum = parsedRoom
        )

        if parts.count >= 1 do
        (
            local lastPart = parts[parts.count] as integer
            if lastPart != undefined do shotNum = lastPart
        )

        if parts.count >= 3 and (stricmp parts[parts.count - 1] "tech" == 0) then
        (
            isTech = 0
            local cutLen = parts[parts.count - 1].count + parts[parts.count].count + 2
            if camName.count > cutLen do
                basePrefix = substring camName 1 (camName.count - cutLen)
        )
        else if (findString (toLower camName) "_tech_") != undefined or (findString (toLower camName) "_tech") != undefined then
        (
            isTech = 0
            local idx = findString (toLower camName) "_tech"
            if idx != undefined and idx > 1 do
                basePrefix = substring camName 1 (idx - 1)
        )
        else if parts.count >= 2 and (parts[parts.count] as integer) != undefined then
        (
            isTech = 1
            local cutLen = parts[parts.count].count + 1
            if camName.count > cutLen do
                basePrefix = substring camName 1 (camName.count - cutLen)
        )

        return #(roomNum, toLower basePrefix, isTech, shotNum, basePrefix)
    ),

    fn isCameraInBatch cam =
    (
        if not (isValidNode cam) do return false
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if v.camera == cam do return true
        )
        return false
    ),

    fn findBatchViewForCamera cam oldName:"" =
    (
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if v.camera == cam do return i
        )
        if oldName != "" do
        (
            local idx1 = batchRenderMgr.FindView oldName
            if idx1 > 0 do return idx1
        )
        local idx2 = batchRenderMgr.FindView cam.name
        if idx2 > 0 do return idx2
        return 0
    ),

    fn refreshBatchRenderUI =
    (
        try
        (
            if (windows.getChildHWND 0 "Batch Render") != undefined do
            (
                actionMan.executeAction -43434444 "4096"
                actionMan.executeAction -43434444 "4096"
            )
        )catch()
    ),

    fn openBatchRenderUI =
    (
        try
        (
            if (windows.getChildHWND 0 "Batch Render") != undefined then
            (
                actionMan.executeAction -43434444 "4096"
                actionMan.executeAction -43434444 "4096"
            )
            else
            (
                actionMan.executeAction -43434444 "4096"
            )
        )catch()
    ),

    fn buildCameraPreviewList =
    (
        camListNodes = #()
        local displayItems = #()

        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if isValidNode v.camera do
            (
                local c = v.camera
                local w = if v.width != undefined and v.width > 0 then v.width else renderWidth
                local h = if v.height != undefined and v.height > 0 then v.height else renderHeight
                local frm = if v.startFrame != undefined then ((v.startFrame as integer) / TicksPerFrame) else 0
                local enPrefix = if v.enabled then "[✓] " else "[ВЫКЛ] "
                local lineStr = enPrefix + c.name + "   |   " + (w as string) + " x " + (h as string) + "   |   Кадр: " + (frm as string)
                append camListNodes c
                append displayItems lineStr
            )
        )

        return displayItems
    ),

    fn isUIDisplayed = (rol_CoronaAutoTechMgr != undefined and rol_CoronaAutoTechMgr.isDisplayed),

    fn setStatus txt kind:#idle = (
        if uiStatus == undefined do return undefined
        uiStatus.Text = txt
        local c = case kind of (
            #ok: (color 130 196 112)
            #err: (color 226 92 80)
            default: (color 168 152 136)
        )
        local dc = (dotNetClass "System.Drawing.Color").FromArgb 255 (c.r as integer) (c.g as integer) (c.b as integer)
        uiStatus.ForeColor = dc
        if uiDot != undefined do uiDot.BackColor = dc
    ),

    fn getSelectedCamIdx = (
        if uiCamList == undefined do return 0
        return (uiCamList.SelectedIndex + 1)
    ),

    fn refreshPreviewListUI selectCam:undefined =
    (
        if not (isUIDisplayed()) or uiCamList == undefined do return()
        uiBusy = true
        local items = buildCameraPreviewList()
        uiCamList.Items.Clear()
        for it in items do uiCamList.Items.Add it

        local selIdx = 0
        if selectCam != undefined do
            selIdx = findItem camListNodes selectCam
        if selIdx == 0 and items.count > 0 do
            selIdx = 1

        if selIdx > 0 and selIdx <= camListNodes.count then
        (
            uiCamList.SelectedIndex = selIdx - 1
            try(uiCamList.TopIndex = if selIdx > 3 then (selIdx - 3) else 0)catch()
            local c = camListNodes[selIdx]
            local res = getResolutionForCamera c
            local frm = getFrameForCamera c
            if uiEditName != undefined do uiEditName.Text = c.name
            if uiEditW != undefined do uiEditW.Text = (res[1] as string)
            if uiEditH != undefined do uiEditH.Text = (res[2] as string)
            if uiEditFrame != undefined do uiEditFrame.Text = (frm as string)
        )
        else
        (
            if uiEditName != undefined do uiEditName.Text = ""
        )
        uiBusy = false
    ),

    fn getHeaderLogoBitmap =
    (
        local b48 = bitmap 48 48 color:(color 59 59 59)
        if doesFileExist logoPath do
        (
            try
            (
                local src = openBitmap logoPath
                if src != undefined do
                (
                    copy src b48
                    close src
                )
            )catch()
        )
        return b48
    ),

    fn installToolbarMacro showMsg:false =
    (
        local iconsDir = getDir #userIcons
        makeDir iconsDir all:true

        if doesFileExist logoPath do
        (
            try
            (
                local src = openBitmap logoPath
                if src != undefined do
                (
                    local b24i = bitmap 24 24 filename:(iconsDir + "\\CoronaAutoTechMgr_24i.bmp")
                    copy src b24i; save b24i; close b24i
                    local b24a = bitmap 24 24 color:white filename:(iconsDir + "\\CoronaAutoTechMgr_24a.bmp")
                    save b24a; close b24a

                    local b16i = bitmap 16 16 filename:(iconsDir + "\\CoronaAutoTechMgr_16i.bmp")
                    copy src b16i; save b16i; close b16i
                    local b16a = bitmap 16 16 color:white filename:(iconsDir + "\\CoronaAutoTechMgr_16a.bmp")
                    save b16a; close b16a

                    close src
                )
            )catch()
        )

        local userScriptsDir = getDir #userScripts
        makeDir userScriptsDir all:true
        local installedScriptPath = userScriptsDir + "\\Corona_Auto_Tech_Cameras.ms"
        if scriptSourcePath != "" and doesFileExist scriptSourcePath and (stricmp scriptSourcePath installedScriptPath != 0) do
        (
            try(deleteFile installedScriptPath)catch()
            try(copyFile scriptSourcePath installedScriptPath)catch()
        )

        local macroCode = "macroScript CoronaAutoTechCamMgr\n" +
            "category:\"3ds MAXScripts\"\n" +
            "buttonText:\"Auto Tech Cams\"\n" +
            "toolTip:\"Corona Auto Tech & Batch Manager\"\n" +
            "icon:#(\"CoronaAutoTechMgr\", 1)\n" +
            "(\n" +
            "    on execute do\n" +
            "    (\n" +
            "        local p0 = \"D:\\\\Новый плагин\\\\Corona_Auto_Tech_Cameras.ms\"\n" +
            "        local p1 = \"D:\\\\Corona_Auto_Tech_Cameras.ms\"\n" +
            "        local p2 = (getDir #userScripts) + \"\\\\Corona_Auto_Tech_Cameras.ms\"\n" +
            "        if doesFileExist p0 then fileIn p0\n" +
            "        else if doesFileExist p1 then fileIn p1\n" +
            "        else if doesFileExist p2 then fileIn p2\n" +
            "        else messageBox \"Скрипт Corona_Auto_Tech_Cameras.ms не найден!\"\n" +
            "    )\n" +
            ")\n"
        try(execute macroCode)catch()
        try(colorman.reInitIcons())catch()

        if showMsg do
        (
            try(actionMan.executeAction 0 "59226")catch()
            messageBox ("Иконка (Логотип №1) и кнопка успешно зарегистрированы в 3ds Max!\n\n" +
                "Как вытащить кнопку на панель (Toolbar):\n" +
                "1. В открывшемся окне Customize User Interface перейдите на вкладку 'Toolbars'\n" +
                "2. Выберите Category: '3ds MAXScripts'\n" +
                "3. Перетащите 'Corona Auto Tech & Batch Manager' мышкой на вашу верхнюю панель инструментов!") title:"Установка в Toolbar"
        )
    ),

    -- =========================================================================
    -- ПРЕСЕТЫ TONE MAPPING CORONA (.CONF) И УПРАВЛЕНИЕ КАМЕРАМИ
    -- =========================================================================
    fn hasCoronaPostFp =
    (
        try((CoronaRenderer.CoronaFp.loadPostSettings != undefined) and (CoronaRenderer.CoronaFp.savePostSettings != undefined))catch(false)
    ),

    fn saveVfbBackup =
    (
        if not (hasCoronaPostFp()) do return ""
        local hasPipe = try(renderers.current.colormap_pipeline != undefined)catch(false)
        if not hasPipe do return ""
        local tmpFile = (getDir #temp) + "\\CL_vfb_backup_" + ((timeStamp() as integer) as string) + ".conf"
        try
        (
            CoronaRenderer.CoronaFp.savePostSettings tmpFile
            if doesFileExist tmpFile do return tmpFile
        )catch()
        return ""
    ),

    fn restoreVfbBackup tmpFile =
    (
        if tmpFile == undefined or tmpFile == "" do return false
        if doesFileExist tmpFile do
        (
            try(CoronaRenderer.CoronaFp.loadPostSettings tmpFile)catch()
            try(deleteFile tmpFile)catch()
        )
        return true
    ),

    fn getTargetCameraForToneMapping =
    (
        local targetCam = undefined
        if isUIDisplayed() do
        (
            local sIdx = getSelectedCamIdx()
            if sIdx > 0 and sIdx <= camListNodes.count do targetCam = camListNodes[sIdx]
        )
        if not (isValidNode targetCam) and selection.count == 1 and (superClassOf selection[1] == camera) do
            targetCam = selection[1]
        if not (isValidNode targetCam) do targetCam = viewport.getCamera()
        return targetCam
    ),

    fn applyPostprocessConfToCamera cam confPath restoreVfb:true =
    (
        if not (isValidNode cam) do return false
        if not (isProperty cam #colorMappingPipeline) or not (isProperty cam #colorMappingOverride) do return false
        if not (doesFileExist confPath) do return false
        if not (hasCoronaPostFp()) do return false

        local backupFile = if restoreVfb then (this.saveVfbBackup()) else ""
        local ok = false
        try
        (
            -- Нативная C++ загрузка Corona: каждый вызов создаёт чистый, валидный экземпляр пайплайна
            CoronaRenderer.CoronaFp.loadPostSettings confPath
            local toCopy = renderers.current.colormap_pipeline
            if toCopy != undefined do
            (
                cam.colorMappingPipeline = toCopy
                cam.colorMappingOverride = true
                ok = true
            )
        )catch(ok = false)

        if restoreVfb do this.restoreVfbBackup backupFile
        if ok do try(setAppData cam 778840 confPath)catch()
        return ok
    ),

    fn resetCameraPostprocess cam =
    (
        if not (isValidNode cam) do return false
        try(if isProperty cam #colorMappingOverride do cam.colorMappingOverride = false)catch()
        try(if isProperty cam #colorMappingPipeline do cam.colorMappingPipeline = undefined)catch()
        try(setAppData cam 778840 "")catch()
        return true
    ),

    fn applyPresetToSelectedCamera =
    (
        if not (doesFileExist presetConfPath) do
        (
            messageBox ("Файл пресета Tone Mapping не найден:\n" + presetConfPath) title:"Ошибка"
            return ""
        )
        local c = this.getTargetCameraForToneMapping()
        if not (isValidNode c) do
        (
            messageBox "Выберите камеру в списке, в сцене или перейдите в вид из камеры!" title:"Внимание"
            return ""
        )
        if not (isProperty c #colorMappingPipeline) or not (isProperty c #colorMappingOverride) do
        (
            messageBox ("Камера [" + c.name + "] не поддерживает Corona Tone Mapping (требуется CoronaCam).") title:"Внимание"
            return ""
        )
        if this.applyPostprocessConfToCamera c presetConfPath restoreVfb:true then
            ("Пресет Tone Mapping применён к камере [" + c.name + "]")
        else
            "Не удалось применить пресет Tone Mapping к выбранной камере."
    ),

    fn applyPresetToRoomCameras rowIdx =
    (
        if not (doesFileExist presetConfPath) do
        (
            messageBox ("Файл пресета Tone Mapping не найден:\n" + presetConfPath) title:"Ошибка"
            return ""
        )
        if rowIdx < 1 or rowIdx > rows.count do return ""
        local baseRoom = makePrefix rows[rowIdx].num rows[rowIdx].name
        if baseRoom == "" do return ""

        local backupFile = this.saveVfbBackup()
        local count = 0
        for c in cameras where (classOf c != Targetobject) and (isProperty c #colorMappingPipeline) and (isProperty c #colorMappingOverride) do
        (
            local parsed = this.parseCameraName c.name
            if (stricmp parsed[5] baseRoom == 0) or (matchPattern c.name pattern:(baseRoom + "_*") ignoreCase:true) do
            (
                if this.applyPostprocessConfToCamera c presetConfPath restoreVfb:false do count += 1
            )
        )
        this.restoreVfbBackup backupFile
        return ("Пресет Tone Mapping применён к камерам [" + baseRoom + "]: " + (count as string) + " шт.")
    ),

    fn applyPresetToAllCameras =
    (
        if not (doesFileExist presetConfPath) do
        (
            messageBox ("Файл пресета Tone Mapping не найден:\n" + presetConfPath) title:"Ошибка"
            return ""
        )
        local backupFile = this.saveVfbBackup()
        local count = 0
        for c in cameras where (classOf c != Targetobject) and (isProperty c #colorMappingPipeline) and (isProperty c #colorMappingOverride) do
        (
            if this.applyPostprocessConfToCamera c presetConfPath restoreVfb:false do count += 1
        )
        this.restoreVfbBackup backupFile
        return ("Пресет Tone Mapping применён ко ВСЕМ камерам (" + (count as string) + " шт.)")
    ),

    fn resetSelectedCameraPreset =
    (
        local c = this.getTargetCameraForToneMapping()
        if not (isValidNode c) do
        (
            messageBox "Выберите камеру в списке или в сцене!" title:"Внимание"
            return ""
        )
        this.resetCameraPostprocess c
        return ("Пресет Tone Mapping сброшен для камеры: " + c.name + " (использует глобальные настройки)")
    ),

    fn bakeVfbToneMappingToSelectedCamera =
    (
        local targetCam = this.getTargetCameraForToneMapping()
        if not (isValidNode targetCam) do
        (
            messageBox "Выберите камеру в списке, в сцене или перейдите в вид из камеры!" title:"Внимание"
            return ""
        )
        if not (isProperty targetCam #colorMappingPipeline) or not (isProperty targetCam #colorMappingOverride) do
        (
            messageBox ("Камера [" + targetCam.name + "] не поддерживает Corona Tone Mapping (требуется CoronaCam).") title:"Внимание"
            return ""
        )
        if not (hasCoronaPostFp()) do
        (
            messageBox "Corona Renderer не активен или не поддерживает экспорт Tone Mapping." title:"Внимание"
            return ""
        )

        local globalPipeline = try(renderers.current.colormap_pipeline)catch(undefined)
        if globalPipeline == undefined do
        (
            messageBox "Пайплайн Tone Mapping в VFB пуст или ещё не инициализирован." title:"Внимание"
            return ""
        )

        local tmpBakeConf = (getDir #temp) + "\\CL_vfb_bake_" + ((timeStamp() as integer) as string) + ".conf"
        local ok = false
        try
        (
            CoronaRenderer.CoronaFp.savePostSettings tmpBakeConf
            if doesFileExist tmpBakeConf do
            (
                ok = this.applyPostprocessConfToCamera targetCam tmpBakeConf restoreVfb:false
                try(deleteFile tmpBakeConf)catch()
            )
        )catch(ok = false)

        if not ok do
        (
            try
            (
                targetCam.colorMappingPipeline = copy globalPipeline
                targetCam.colorMappingOverride = true
                ok = true
            )catch(ok = false)
        )

        if ok then
            return ("Tone Mapping из VFB запечён в камеру (независимая копия): " + targetCam.name)
        else
            return ("Не удалось запечь Tone Mapping в камеру: " + targetCam.name)
    ),

    fn loadCamToneMappingToVfb =
    (
        local targetCam = this.getTargetCameraForToneMapping()
        if not (isValidNode targetCam) do
        (
            messageBox "Выберите камеру в списке, в сцене или перейдите в вид из камеры!" title:"Внимание"
            return ""
        )

        local camPipeline = try(targetCam.colorMappingPipeline)catch(undefined)
        if camPipeline == undefined do
        (
            messageBox ("У камеры " + targetCam.name + " нет своего стэка Tone Mapping (использует глобальный VFB).") title:"Информация"
            return ""
        )

        local ok = false
        try(renderers.current.colormap_pipeline = copy camPipeline; ok = true)catch()
        if not ok do try(renderers.current.colormap_pipeline = camPipeline; ok = true)catch()
        return ("Tone Mapping камеры " + targetCam.name + " загружен в VFB.")
    ),

    fn saveVfbToPresetConfFile =
    (
        if presetConfPath == undefined or presetConfPath == "" do
        (
            messageBox "Укажите путь к файлу пресета (.conf)!" title:"Ошибка"
            return ""
        )
        try
        (
            makeDir (getFilenamePath presetConfPath) all:true
            CoronaRenderer.CoronaFp.savePostSettings presetConfPath
            return ("Текущий Tone Mapping из VFB успешно сохранён в файл:\n" + presetConfPath)
        )
        catch
        (
            return "Не удалось сохранить VFB в файл пресета."
        )
    ),

    -- =========================================================================
    -- МАСШТАБИРОВАНИЕ РАЗРЕШЕНИЯ (ДЛЯ ЧИСТОВЫХ РЕНДЕРОВ ВО ВРЕМЯ РЕДАКЦИИ)
    -- =========================================================================
    fn scaleResolutionsByMultiplier mult targetScope:#all =
    (
        if mult <= 0.05 do return ""
        resMultiplier = mult
        local updatedCount = 0
        local targetRoomPrefix = ""
        if targetScope == #room and activeTechRowIdx >= 1 and activeTechRowIdx <= rows.count do
        (
            targetRoomPrefix = makePrefix rows[activeTechRowIdx].num rows[activeTechRowIdx].name
        )

        local selCam = if (isUIDisplayed()) then
        (
            local sIdx = getSelectedCamIdx()
            if sIdx > 0 and sIdx <= camListNodes.count then camListNodes[sIdx] else undefined
        ) else undefined

        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            local c = v.camera
            local shouldScale = false

            if targetScope == #all then
            (
                shouldScale = true
            )
            else if targetScope == #room then
            (
                local vName = if (isValidNode c) then c.name else v.name
                local parsed = this.parseCameraName vName
                if (stricmp parsed[5] targetRoomPrefix == 0) or (matchPattern vName pattern:(targetRoomPrefix + "_*") ignoreCase:true) do
                    shouldScale = true
            )
            else if targetScope == #selected then
            (
                if isValidNode c and c == selCam do shouldScale = true
            )

            if shouldScale do
            (
                local baseRes = if isValidNode c then (getCameraBaseResolution c) else #(v.width, v.height)
                if baseRes != undefined and baseRes[1] > 0 and baseRes[2] > 0 do
                (
                    local newW = ((floor (((baseRes[1] as float) * mult / 10.0) + 0.5)) as integer) * 10
                    local newH = ((floor (((baseRes[2] as float) * mult / 10.0) + 0.5)) as integer) * 10
                    if newW < 64 do newW = 64
                    if newH < 64 do newH = 64

                    try(v.width = newW)catch()
                    try(v.height = newH)catch()
                    if isValidNode c do saveResolutionToCameraNode c newW newH setBase:false
                    updatedCount += 1
                )
            )
        )

        saveToScene()
        refreshBatchRenderUI()
        refreshPreviewListUI selectCam:selCam
        if (viewport.getCamera() != undefined) do
            syncViewportToCameraResolution (viewport.getCamera()) fromRedraw:false

        local scopeName = case targetScope of
        (
            #all: "ко ВСЕМ камерам Batch Render"
            #room: ("к комнате [" + targetRoomPrefix + "]")
            #selected: "к выбранной камере"
        )
        return ("Применён масштаб " + (mult as string) + "x " + scopeName + " (" + (updatedCount as string) + " камер)")
    ),

    -- =========================================================================
    -- ПО-КОМНАТНОЕ ВКЛЮЧЕНИЕ / ОТКЛЮЧЕНИЕ КАМЕР В BATCH RENDER
    -- =========================================================================
    fn setRoomBatchRenderEnabled rowIdx state =
    (
        if rowIdx < 1 or rowIdx > rows.count do return 0
        local r = rows[rowIdx]
        r.enabledInBatch = state
        local baseRoom = makePrefix r.num r.name
        if baseRoom == "" do return 0

        local affectedCount = 0
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            local vName = if (isValidNode v.camera) then v.camera.name else v.name
            local parsed = this.parseCameraName vName
            if (stricmp parsed[5] baseRoom == 0) or (matchPattern vName pattern:(baseRoom + "_*") ignoreCase:true) do
            (
                try(v.enabled = state)catch()
                affectedCount += 1
            )
        )
        this.saveToScene()
        this.refreshBatchRenderUI()
        this.refreshPreviewListUI()
        return affectedCount
    ),

    fn setAllRoomsBatchRenderEnabled state =
    (
        for r in rows do r.enabledInBatch = state
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            try(v.enabled = state)catch()
        )
        this.saveToScene()
        this.showUI()
        this.refreshBatchRenderUI()
        this.refreshPreviewListUI()
    ),

    fn toggleSelectedCamBatchEnabled =
    (
        if rol_CoronaAutoTechMgr == undefined or not rol_CoronaAutoTechMgr.isDisplayed do return ""
        local sIdx = rol_CoronaAutoTechMgr.lbx_cams.selection
        if sIdx < 1 or sIdx > camListNodes.count do return ""
        local c = camListNodes[sIdx]
        if not (isValidNode c) do return ""

        local vIdx = this.findBatchViewForCamera c
        if vIdx > 0 do
        (
            local v = batchRenderMgr.GetView vIdx
            v.enabled = not v.enabled
            this.refreshBatchRenderUI()
            this.refreshPreviewListUI selectCam:c
            return (c.name + " -> Batch Render: " + (if v.enabled then "ВКЛ" else "ВЫКЛ"))
        )
        return ""
    ),

    -- =========================================================================
    -- МАТЕМАТИКА И АНАЛИЗ СПЛАЙНА КОМНАТЫ ДЛЯ АВТО-ГЕНЕРАЦИИ TECH-КАМЕР
    -- =========================================================================
    fn wrapIdx idx count =
    (
        local r = idx
        while r < 1 do r += count
        while r > count do r -= count
        return r
    ),

    fn nextIdx idx count =
    (
        if idx >= count then 1 else (idx + 1)
    ),

    fn cross2D vA vB =
    (
        vA.x * vB.y - vA.y * vB.x
    ),

    fn polygonCenter pts =
    (
        local c = [0,0,0]
        if pts.count == 0 do return c
        for p in pts do c += p
        return (c / pts.count)
    ),

    fn polygonSignedArea pts =
    (
        local area = 0.0
        for i = 1 to pts.count do
        (
            local j = nextIdx i pts.count
            area += (pts[i].x * pts[j].y - pts[j].x * pts[i].y)
        )
        return (area * 0.5)
    ),

    fn getActiveSubSplineIndex node =
    (
        local targetSp = 1
        try
        (
            local spCount = numSplines node
            if spCount > 1 do
            (
                local selSp = getSplineSelection node
                if selSp.count >= 1 then
                (
                    targetSp = selSp[1]
                )
                else
                (
                    for s = 1 to spCount do
                    (
                        local segSel = getSegSelection node s
                        local knotSel = getKnotSelection node s
                        if segSel.count > 0 or knotSel.count > 0 do
                        (
                            targetSp = s
                            exit
                        )
                    )
                )
            )
        )catch()
        return targetSp
    ),

    fn readRoomSplinePoints node subSplineIdx:undefined =
    (
        if not (isValidNode node) do return #()
        if (superClassOf node != shape) do return #()

        -- 1. Если это стандартный Rectangle: точнейший математический расчёт 4 углов в мировых координатах
        if classOf node == Rectangle then
        (
            local hw = node.width * 0.5
            local hl = node.length * 0.5
            local tm = node.transform
            return #(
                [-hw,  hl, 0.0] * tm,
                [ hw,  hl, 0.0] * tm,
                [ hw, -hl, 0.0] * tm,
                [-hw, -hl, 0.0] * tm
            )
        )

        -- 2. Если это Editable Spline / SplineShape / Line: читаем напрямую без дублирования и конверсий
        local targetSp = if subSplineIdx != undefined then subSplineIdx else (this.getActiveSubSplineIndex node)
        local isDirectSpline = (classOf node == SplineShape or classOf node == line)
        if not isDirectSpline do
        (
            try(isDirectSpline = ((numSplines node) >= 1))catch(isDirectSpline = false)
        )

        local pts = #()
        if isDirectSpline then
        (
            local spCount = numSplines node
            if targetSp > spCount or targetSp < 1 do targetSp = 1

            if spCount >= 1 and (isClosed node targetSp) do
            (
                local kCount = numKnots node targetSp
                local nodeTm = node.objecttransform
                if kCount == 4 then
                (
                    for k = 1 to 4 do
                    (
                        local localP = getKnotPoint node targetSp k
                        append pts (localP * nodeTm)
                    )
                )
                else if kCount > 4 then
                (
                    local minX = 1e30; local maxX = -1e30
                    local minY = 1e30; local maxY = -1e30
                    local sumZ = 0.0
                    for k = 1 to kCount do
                    (
                        local localP = getKnotPoint node targetSp k
                        local wp = localP * nodeTm
                        if wp.x < minX do minX = wp.x
                        if wp.x > maxX do maxX = wp.x
                        if wp.y < minY do minY = wp.y
                        if wp.y > maxY do maxY = wp.y
                        sumZ += wp.z
                    )
                    local avgZ = sumZ / kCount
                    pts = #(
                        [minX, maxY, avgZ],
                        [maxX, maxY, avgZ],
                        [maxX, minY, avgZ],
                        [minX, minY, avgZ]
                    )
                )
            )
        )
        else
        (
            -- 3. Для прочих параметрических сплайнов: аккуратный снапшот с сохранением матрицы
            local savedTM = node.objecttransform
            local tempNode = undefined
            with redraw off
            (
                undo off
                (
                    try
                    (
                        tempNode = copy node
                        convertToSplineShape tempNode
                        tempNode.transform = savedTM
                        local spCount = numSplines tempNode
                        if targetSp > spCount or targetSp < 1 do targetSp = 1
                        if spCount >= 1 and (isClosed tempNode targetSp) do
                        (
                            local kCount = numKnots tempNode targetSp
                            for k = 1 to (if kCount >= 4 then 4 else kCount) do
                            (
                                local localP = getKnotPoint tempNode targetSp k
                                append pts (localP * tempNode.objecttransform)
                            )
                        )
                    )catch()
                    if isValidNode tempNode do try(delete tempNode)catch()
                )
            )
        )

        if pts.count == 4 do
        (
            local minZ = pts[1].z
            for p in pts do (if p.z < minZ do minZ = p.z)
            for i = 1 to 4 do pts[i] = [pts[i].x, pts[i].y, minZ]
        )

        return pts
    ),

    fn buildAutoClockwiseWallOrder pts startOffset =
    (
        if pts.count != 4 do return #()

        local area = polygonSignedArea pts
        local stepDir = if area > 0.0 then -1 else 1

        local topSeg = 1
        local bestScore = -1e30
        for s = 1 to 4 do
        (
            local sNext = nextIdx s 4
            local mid = (pts[s] + pts[sNext]) * 0.5
            local score = mid.y
            if score > bestScore do
            (
                bestScore = score
                topSeg = s
            )
        )

        local baseCW = #()
        for k = 0 to 3 do
        (
            append baseCW (wrapIdx (topSeg + k * stepDir) 4)
        )

        local finalOrder = #()
        for k = 1 to 4 do
        (
            local shiftedIdx = wrapIdx (k + startOffset) 4
            append finalOrder baseCW[shiftedIdx]
        )
        return finalOrder
    ),

    fn getWallSideName pts segIdx centerPt =
    (
        local sNext = nextIdx segIdx 4
        local mid = (pts[segIdx] + pts[sNext]) * 0.5
        local dir = mid - centerPt
        if (abs dir.y) >= (abs dir.x) then
            (if dir.y >= 0 then "Верх" else "Низ")
        else
            (if dir.x >= 0 then "Прав" else "Лев")
    ),

    fn getInwardNormal pts segIdx centerPt =
    (
        local sNext = nextIdx segIdx pts.count
        local edge = pts[sNext] - pts[segIdx]
        local n = normalize [-edge.y, edge.x, 0.0]
        local mid = (pts[segIdx] + pts[sNext]) * 0.5
        if (dot n (centerPt - mid)) < 0.0 do n = -n
        return n
    ),

    fn raySegmentDist rayOrig rayDir segA segB =
    (
        local segVec = segB - segA
        local denom = cross2D rayDir segVec
        if (abs denom) < 0.0001 do return undefined
        local diff = segA - rayOrig
        local rayDist = (cross2D diff segVec) / denom
        local segParam = (cross2D diff rayDir) / denom
        if rayDist > 0.0001 and segParam >= -0.001 and segParam <= 1.001 then
            rayDist
        else
            undefined
    ),

    fn getDepthToOppositeWall pts targetPt inwardNorm sourceSeg =
    (
        local minDist = 1e30
        for s = 1 to pts.count where s != sourceSeg do
        (
            local sNext = nextIdx s pts.count
            local d = raySegmentDist targetPt inwardNorm pts[s] pts[sNext]
            if d != undefined and d < minDist do minDist = d
        )
        if minDist == 1e30 then undefined else minDist
    ),

    -- Расчёт разрешения (Ш x В) с учётом ограничения по широкой стороне (п.4)
    fn calcTechWallResolution baseW baseH sectionWidthWorld axisHeightWorld roomHeightWorld =
    (
        local w = baseW
        local h = baseH

        if techAutoWallAspect do
        (
            local lowerH = axisHeightWorld
            local upperH = roomHeightWorld - axisHeightWorld
            local halfVert = if upperH > lowerH then upperH else lowerH
            local effectiveWallHeight = halfVert * 2.0
            if effectiveWallHeight > 0.001 and sectionWidthWorld > 0.001 do
            (
                local rawH = (baseW as float) * (effectiveWallHeight / sectionWidthWorld)
                local roundedH = ((floor ((rawH / 50.0) + 0.5)) as integer) * 50
                local minH = (((floor (((baseW as float) * 0.45) / 50.0 + 0.5)) as integer) * 50)
                local maxH = (((floor (((baseW as float) * 1.35) / 50.0 + 0.5)) as integer) * 50)
                if roundedH < minH do roundedH = minH
                if roundedH > maxH do roundedH = maxH
                h = roundedH
            )
        )

        -- Применяем ограничение по широкой стороне (п.4)
        local clamped = clampToMaxDimension w h
        return clamped
    ),

    fn calcRequiredCamDistance sectionWidthWorld camW camH axisHeightWorld roomHeightWorld =
    (
        local hFOV = 2.0 * atan (techSensorWidth / (2.0 * techFocalLength))
        local aspect = (camW as float) / (camH as float)
        local vFOV = 2.0 * atan ((tan (hFOV * 0.5)) / aspect)

        local padFactor = 1.0 + (techFramePadding / 100.0)
        local halfW = sectionWidthWorld * 0.5 * padFactor

        local lowerH = axisHeightWorld
        local upperH = roomHeightWorld - axisHeightWorld
        local maxVert = if upperH > lowerH then upperH else lowerH
        local halfH = maxVert * padFactor

        local distH = halfW / (tan (hFOV * 0.5))
        local distV = halfH / (tan (vFOV * 0.5))
        return (if distH > distV then distH else distV)
    ),

    fn analyzeTechRoomSpline =
    (
        if not (isValidNode techSplineNode) do
        (
            techRoomPoints = #()
            techWallOrder = #()
            return false
        )

        local pts = readRoomSplinePoints techSplineNode
        if pts.count != 4 do
        (
            techRoomPoints = #()
            techWallOrder = #()
            return false
        )

        techRoomPoints = pts
        techRoomCenter = polygonCenter pts
        techFloorZ = pts[1].z
        techWallOrder = buildAutoClockwiseWallOrder pts techStartOffset
        return true
    ),

    fn refreshTechGeneratorUI =
    (
        if not (isUIDisplayed()) do return()

        uiBusy = true
        local roomItems = #()
        for i = 1 to rows.count do
        (
            local r = rows[i]
            local p = makePrefix r.num r.name
            if p == "" do p = ("Строка " + (i as string) + " (пусто)")
            append roomItems p
        )
        if activeTechRowIdx < 1 or activeTechRowIdx > rows.count do activeTechRowIdx = 1
        if uiTechRoom != undefined do (
            uiTechRoom.Text = roomItems[activeTechRowIdx] + " ▾"
        )

        local curRow = rows[activeTechRowIdx]
        techStartOffset = curRow.startWallOffset
        techWallCounts = #(curRow.w1Count, curRow.w2Count, curRow.w3Count, curRow.w4Count)
        techSplineNode = undefined

        if curRow.splineHandle != 0 do
        (
            local foundNode = maxOps.getNodeByHandle curRow.splineHandle
            if isValidNode foundNode do techSplineNode = foundNode
        )

        for w = 1 to 4 do (
            if uiWBoxes.count >= w and uiWBoxes[w] != undefined do uiWBoxes[w].Text = (techWallCounts[w] as string)
        )

        if isValidNode techSplineNode and analyzeTechRoomSpline() then
        (
            if uiPickSpline != undefined do uiPickSpline.Text = "Сплайн: " + techSplineNode.name
            local s1 = techWallOrder[1]
            local s2 = techWallOrder[2]
            local s3 = techWallOrder[3]
            local s4 = techWallOrder[4]

            local len1 = ((worldToMm (distance techRoomPoints[s1] techRoomPoints[nextIdx s1 4])) + 0.5) as integer
            local len2 = ((worldToMm (distance techRoomPoints[s2] techRoomPoints[nextIdx s2 4])) + 0.5) as integer
            local len3 = ((worldToMm (distance techRoomPoints[s3] techRoomPoints[nextIdx s3 4])) + 0.5) as integer
            local len4 = ((worldToMm (distance techRoomPoints[s4] techRoomPoints[nextIdx s4 4])) + 0.5) as integer

            local side1 = getWallSideName techRoomPoints s1 techRoomCenter
            local side2 = getWallSideName techRoomPoints s2 techRoomCenter
            local side3 = getWallSideName techRoomPoints s3 techRoomCenter
            local side4 = getWallSideName techRoomPoints s4 techRoomCenter

            if uiWallLbls.count >= 4 do (
                uiWallLbls[1].Text = "Стена 1 (" + side1 + ", " + (len1 as string) + "мм):"
                uiWallLbls[2].Text = "Стена 2 (" + side2 + ", " + (len2 as string) + "мм):"
                uiWallLbls[3].Text = "Стена 3 (" + side3 + ", " + (len3 as string) + "мм):"
                uiWallLbls[4].Text = "Стена 4 (" + side4 + ", " + (len4 as string) + "мм):"
            )
            if uiShiftWall != undefined do uiShiftWall.Text = "Стартовая: №1 (" + side1 + ") ⟳"
        )
        else
        (
            if uiPickSpline != undefined do uiPickSpline.Text = "Выбрать сплайн комнаты"
            if uiWallLbls.count >= 4 do (
                uiWallLbls[1].Text = "Стена 1 (Верх):"
                uiWallLbls[2].Text = "Стена 2 (Прав):"
                uiWallLbls[3].Text = "Стена 3 (Низ):"
                uiWallLbls[4].Text = "Стена 4 (Лев):"
            )
            if uiShiftWall != undefined do uiShiftWall.Text = "Стартовая стена ⟳"
        )
        uiBusy = false
    ),

    fn setFirstAvailableProp obj propNames val =
    (
        for pn in propNames do
        (
            if isProperty obj pn do
            (
                try
                (
                    setProperty obj pn val
                    return pn
                )catch()
            )
        )
        return undefined
    ),

    fn configureCoronaTechCamera camNode camDist roomDepth isOutside =
    (
        setFirstAvailableProp camNode #(#sensorWidth, #filmWidth, #sensor_width) techSensorWidth
        local fProp = setFirstAvailableProp camNode #(#focalLength, #focal_length, #focal_length_mm) techFocalLength
        if fProp == undefined do
        (
            local hFOV = 2.0 * atan (techSensorWidth / (2.0 * techFocalLength))
            setFirstAvailableProp camNode #(#fov, #FOV) hFOV
        )

        setFirstAvailableProp camNode #(#enableDOF, #enableDof, #use_DOF, #use_dof, #useDOF, #dofEnable) false

        local useClip = (techClipMode == 1 and isOutside and roomDepth != undefined)
        if useClip then
        (
            local extraWorld = mmToWorld techAutoClipExtraMm
            local nearVal = (camDist - roomDepth) + extraWorld
            local minNear = mmToWorld 10.0
            local maxNear = camDist - (mmToWorld 50.0)
            if nearVal < minNear do nearVal = minNear
            if nearVal > maxNear do nearVal = maxNear
            local farVal = camDist + (mmToWorld techRoomHeightMm) * 2.0

            setFirstAvailableProp camNode #(#enableClipping, #clipManually, #useClipping, #use_clipping, #clip_manually) true
            setFirstAvailableProp camNode #(#clippingNear, #nearClip, #nearclip, #near_clip, #nearClipping) nearVal
            setFirstAvailableProp camNode #(#clippingFar, #farClip, #farclip, #far_clip, #farClipping) farVal
            setFirstAvailableProp camNode #(#showClipping, #show_clipping) true
        )
        else
        (
            setFirstAvailableProp camNode #(#enableClipping, #clipManually, #useClipping, #use_clipping, #clip_manually) false
        )
    ),

    fn freeNameFromUnassignedClones targetName ignoreCam:undefined =
    (
        for c in cameras where (classOf c != Targetobject) and (c != ignoreCam) do
        (
            if (stricmp c.name targetName == 0) and not (isCameraInBatch c) do
            (
                c.name = uniqueName "CoronaCam_Clone_"
            )
        )
    ),

    fn getNextShotNumber basePrefix isTechCam ignoreCam:undefined =
    (
        local usedNums = #()
        local searchPrefix = if isTechCam then (basePrefix + "_Tech_") else (basePrefix + "_")

        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            local c = v.camera
            if (c == undefined or c != ignoreCam) do
            (
                local cName = if (isValidNode c) then c.name else v.name
                if isTechCam then
                (
                    if matchPattern cName pattern:(searchPrefix + "*") ignoreCase:true do
                    (
                        local tail = substring cName (searchPrefix.count + 1) -1
                        local num = tail as integer
                        if num != undefined do appendIfUnique usedNums num
                    )
                )
                else
                (
                    if (matchPattern cName pattern:(searchPrefix + "*") ignoreCase:true) and not (matchPattern cName pattern:(basePrefix + "_Tech_*") ignoreCase:true) do
                    (
                        local tail = substring cName (searchPrefix.count + 1) -1
                        local num = tail as integer
                        if num != undefined do appendIfUnique usedNums num
                    )
                )
            )
        )

        local nextNum = 1
        while (findItem usedNums nextNum) > 0 do nextNum += 1
        return nextNum
    ),

    fn applyCoronaDOF cam isTechCam =
    (
        if autoDOF do
        (
            local state = not isTechCam
            try(if isProperty cam #enableDOF do cam.enableDOF = state)catch()
            try(if isProperty cam #enableDof do cam.enableDof = state)catch()
            try(if isProperty cam #dofEnable do cam.dofEnable = state)catch()
            try(if isProperty cam #useDof do cam.useDof = state)catch()
        )
    ),

    fn safeSetBatchViewName bView targetName =
    (
        if bView == undefined or targetName == undefined or targetName == "" do return false
        if (stricmp bView.name targetName == 0) do return true

        local existingIdx = batchRenderMgr.FindView targetName
        if existingIdx == 0 then
        (
            try(bView.name = targetName)catch()
        )
        else
        (
            local sfx = 2
            while (batchRenderMgr.FindView (targetName + "_" + (sfx as string))) > 0 do sfx += 1
            try(bView.name = (targetName + "_" + (sfx as string)))catch()
        )
        return true
    ),

    fn addOrUpdateCameraInBatch cam customFrame:undefined oldName:"" customW:undefined customH:undefined defaultEnabled:true =
    (
        if not (isValidNode cam) do return false

        local parsed = parseCameraName cam.name
        local isTechCam = (parsed[3] == 0)

        local targetFrame = if isTechCam then 0 else artFrame
        if customFrame != undefined do targetFrame = customFrame

        local frameTime = (targetFrame as time)

        local viewIdx = findBatchViewForCamera cam oldName:oldName
        local bView = if viewIdx > 0 then (batchRenderMgr.GetView viewIdx) else (batchRenderMgr.CreateView cam)

        safeSetBatchViewName bView cam.name
        try(bView.camera = cam)catch()
        if viewIdx == 0 do
            try(bView.enabled = defaultEnabled)catch()
        try(bView.overridePreset = true)catch()
        try(bView.startFrame = frameTime)catch()
        try(bView.endFrame = frameTime)catch()

        local resW = customW
        local resH = customH
        if resW == undefined or resH == undefined do
        (
            local foundRes = getResolutionForCamera cam
            if foundRes != undefined do
            (
                resW = foundRes[1]
                resH = foundRes[2]
            )
        )
        if resW != undefined and resH != undefined and resW > 0 and resH > 0 do
        (
            try(bView.width = resW)catch()
            try(bView.height = resH)catch()
            saveResolutionToCameraNode cam resW resH setBase:true
        )

        local outFolder = trimRight outDir "\\/"
        local sep = if addUnderscore then "_" else ""
        local ext = extList[extIdx]
        if outFolder != "" do
        (
            try
            (
                makeDir outFolder all:true
                bView.outputFilename = outFolder + "\\" + cam.name + sep + ext
            )catch()
        )
        return true
    ),

    fn compareBatchViews v1 v2 =
    (
        local p1 = g_CoronaAutoTechMgr.parseCameraName v1[2]
        local p2 = g_CoronaAutoTechMgr.parseCameraName v2[2]

        if p1[1] != p2[1] do return (if p1[1] < p2[1] then -1 else 1)
        local nameCmp = stricmp p1[2] p2[2]
        if nameCmp != 0 do return nameCmp
        if p1[3] != p2[3] do return (if p1[3] < p2[3] then -1 else 1)
        if p1[4] != p2[4] do return (if p1[4] < p2[4] then -1 else 1)

        return (stricmp v1[2] v2[2])
    ),

    fn sortBatchRenderQueue =
    (
        local numViews = batchRenderMgr.numViews
        if numViews < 1 do return false

        local collectedViews = #()
        local seenCameras = #()

        for i = 1 to numViews do
        (
            local v = batchRenderMgr.GetView i
            -- Очищаем мёртвые виды, где камера была удалена из сцены
            if isValidNode v.camera do
            (
                local isDupCam = ((findItem seenCameras v.camera) > 0)
                if not isDupCam do
                (
                    append seenCameras v.camera
                    local vName = v.camera.name
                    append collectedViews #(
                        v.camera,
                        vName,
                        v.outputFilename,
                        v.enabled,
                        v.overridePreset,
                        v.startFrame,
                        v.endFrame,
                        v.width,
                        v.height,
                        v.pixelAspect,
                        v.sceneStateName,
                        v.presetFile
                    )
                )
            )
        )

        if collectedViews.count > 1 do
            qsort collectedViews compareBatchViews

        local curGroupKey = ""
        local curShotIdx = 0
        local outFolder = trimRight outDir "\\/"
        local sep = if addUnderscore then "_" else ""
        local ext = extList[extIdx]

        for k = 1 to collectedViews.count do
        (
            local item = collectedViews[k]
            local parsed = parseCameraName item[2]
            local groupKey = parsed[2] + "#" + (parsed[3] as string)
            if groupKey != curGroupKey then
            (
                curGroupKey = groupKey
                curShotIdx = 1
            )
            else
            (
                curShotIdx += 1
            )

            local baseOrig = parsed[5]
            local isTechCam = (parsed[3] == 0)
            if baseOrig != "" and parsed[1] != 9999 do
            (
                local expectedName = if isTechCam then
                    (baseOrig + "_Tech_" + (curShotIdx as string))
                else
                    (baseOrig + "_" + (curShotIdx as string))

                if (stricmp item[2] expectedName != 0) do
                (
                    item[2] = expectedName
                    if isValidNode item[1] do
                    (
                        freeNameFromUnassignedClones expectedName ignoreCam:item[1]
                        item[1].name = expectedName
                        if isValidNode item[1].target do item[1].target.name = (expectedName + ".Target")
                    )
                    if outFolder != "" do
                        item[3] = outFolder + "\\" + expectedName + sep + ext
                )
            )
        )

        for i = numViews to 1 by -1 do
        (
            try(batchRenderMgr.DeleteView i)catch()
        )

        for item in collectedViews do
        (
            try
            (
                local camNode = if (isValidNode item[1]) then item[1] else undefined
                local newV = batchRenderMgr.CreateView camNode
                safeSetBatchViewName newV item[2]
                if item[3] != undefined and item[3] != "" do
                    try(newV.outputFilename = item[3])catch()
                try(newV.enabled = item[4])catch()
                try(newV.overridePreset = item[5])catch()
                if item[5] == true do
                (
                    try(newV.startFrame = item[6])catch()
                    try(newV.endFrame = item[7])catch()
                    if item[8] != undefined and item[8] > 0 do try(newV.width = item[8])catch()
                    if item[9] != undefined and item[9] > 0 do try(newV.height = item[9])catch()
                    if item[10] != undefined and item[10] > 0 do try(newV.pixelAspect = item[10])catch()
                )
                if item[11] != undefined and item[11] != "" do
                    try(newV.sceneStateName = item[11])catch()
                if item[12] != undefined and item[12] != "" do
                    try(newV.presetFile = item[12])catch()
            )catch()
        )
        return true
    ),

    fn deleteExistingAutoTechCamsForRoom baseRoom =
    (
        local searchPrefix = baseRoom + "_Tech_"
        local toDelCams = #()
        for c in cameras where (classOf c != Targetobject) do
        (
            if (matchPattern c.name pattern:(searchPrefix + "*") ignoreCase:true) and (getAppData c 778830 == "AutoTech") do
            (
                append toDelCams c
            )
        )

        for c in toDelCams do
        (
            for i = batchRenderMgr.numViews to 1 by -1 do
            (
                local v = batchRenderMgr.GetView i
                if v.camera == c or (stricmp v.name c.name == 0) do
                    try(batchRenderMgr.DeleteView i)catch()
            )
            local t = c.target
            try(delete c)catch()
            if isValidNode t do try(delete t)catch()
        )
    ),

    fn generateAutoTechCamerasForRow rowIdx =
    (
        if rowIdx < 1 or rowIdx > rows.count do return ""
        activeTechRowIdx = rowIdx
        local r = rows[rowIdx]
        local baseRoom = makePrefix r.num r.name
        if baseRoom == "" do
        (
            messageBox ("Сначала заполните № и Название комнаты в строке " + (rowIdx as string) + "!") title:"Авто-генератор Tech-камер"
            return ""
        )

        techSplineNode = undefined
        if selection.count == 1 and (superClassOf selection[1] == shape) then
        (
            techSplineNode = selection[1]
            r.splineHandle = techSplineNode.handle
        )
        else if r.splineHandle != 0 then
        (
            local savedNode = maxOps.getNodeByHandle r.splineHandle
            if isValidNode savedNode do techSplineNode = savedNode
        )

        if not (isValidNode techSplineNode) do
        (
            local picked = pickObject prompt:("Укажите замкнутый сплайн (Rectangle/Line) для комнаты: " + baseRoom) filter:(fn f obj = (superClassOf obj == shape))
            if picked == undefined do return ""
            techSplineNode = picked
            r.splineHandle = picked.handle
        )

        techStartOffset = r.startWallOffset
        techWallCounts = #(r.w1Count, r.w2Count, r.w3Count, r.w4Count)

        if not (analyzeTechRoomSpline()) do
        (
            messageBox "Выбранный сплайн должен быть замкнутым контуром комнаты (Rectangle или замкнутый Line)!" title:"Ошибка сплайна"
            return ""
        )

        refreshTechGeneratorUI()

        local totalToCreate = techWallCounts[1] + techWallCounts[2] + techWallCounts[3] + techWallCounts[4]
        if totalToCreate <= 0 do
        (
            messageBox "Количество камер на всех 4 стенах равно 0! Укажите хотя бы 1 камеру." title:"Внимание"
            return ""
        )

        local axisHWorld = mmToWorld techAxisHeightMm
        local roomHWorld = mmToWorld techRoomHeightMm
        local insideClearWorld = mmToWorld techInsideClearanceMm
        local outsideOffWorld = mmToWorld techOutsideOffsetMm

        local createdList = #()
        local outsideClipCount = 0

        undo "Auto Generate Corona Tech Cameras" on
        (
            deleteExistingAutoTechCamsForRoom baseRoom

            local wallColors = #(
                (color 255 95 95),
                (color 90 185 255),
                (color 120 225 120),
                (color 255 195 75)
            )

            for wNum = 1 to 4 do
            (
                local camCount = techWallCounts[wNum]
                if camCount > 0 do
                (
                    local segIdx = techWallOrder[wNum]
                    local nextSegIdx = nextIdx segIdx 4
                    local segStart = techRoomPoints[segIdx]
                    local segEnd = techRoomPoints[nextSegIdx]
                    local edge = segEnd - segStart
                    local wallLen = distance segStart segEnd
                    local sectionW = wallLen / (camCount as float)
                    local inwardNorm = getInwardNormal techRoomPoints segIdx techRoomCenter

                    for cIdx = 1 to camCount do
                    (
                        local frac = ((cIdx as float) - 0.5) / (camCount as float)
                        local targetPt2D = segStart + edge * frac
                        local roomDepth = getDepthToOppositeWall techRoomPoints targetPt2D inwardNorm segIdx
                        if roomDepth == undefined do roomDepth = wallLen

                        -- Вычисляем разрешение с ограничением по широкой стороне (п.4)
                        local wallRes = calcTechWallResolution r.width r.height sectionW axisHWorld roomHWorld
                        local camW = wallRes[1]
                        local camH = wallRes[2]

                        local reqDist = calcRequiredCamDistance sectionW camW camH axisHWorld roomHWorld

                        local camDist = reqDist
                        local isOutside = false

                        case techPlacementMode of
                        (
                            1:
                            (
                                if reqDist <= (roomDepth - insideClearWorld) then
                                (
                                    camDist = reqDist
                                    isOutside = false
                                )
                                else
                                (
                                    local minOut = roomDepth + outsideOffWorld
                                    camDist = if reqDist > minOut then reqDist else minOut
                                    isOutside = true
                                )
                            )
                            2:
                            (
                                local maxIn = roomDepth - insideClearWorld
                                if maxIn < (mmToWorld 200.0) do maxIn = roomDepth * 0.85
                                camDist = if reqDist < maxIn then reqDist else maxIn
                                isOutside = false
                            )
                            3:
                            (
                                local minOut = roomDepth + outsideOffWorld
                                camDist = if reqDist > minOut then reqDist else minOut
                                isOutside = true
                            )
                        )

                        local posZ = techFloorZ + axisHWorld
                        local targetPos = [targetPt2D.x, targetPt2D.y, posZ]
                        local camPos = [targetPt2D.x + inwardNorm.x * camDist, targetPt2D.y + inwardNorm.y * camDist, posZ]

                        local nextShot = getNextShotNumber baseRoom true
                        local camName = baseRoom + "_Tech_" + (nextShot as string)
                        freeNameFromUnassignedClones camName

                        local newCam = undefined
                        local newTgt = Targetobject name:(camName + ".Target") pos:targetPos
                        if (execute "CoronaCam") != undefined then
                            newCam = CoronaCam name:camName pos:camPos
                        else
                            newCam = Physical name:camName pos:camPos

                        try(if isProperty newCam #targeted do newCam.targeted = true)catch()
                        if isProperty newCam #target and newCam.target != undefined and newCam.target != newTgt then
                        (
                            try
                            (
                                newCam.target.pos = targetPos
                                newCam.target.name = (camName + ".Target")
                                delete newTgt
                                newTgt = newCam.target
                            )catch()
                        )
                        else
                        (
                            try(newCam.target = newTgt)catch()
                        )

                        newCam.wirecolor = wallColors[wNum]
                        if isValidNode newTgt do newTgt.wirecolor = wallColors[wNum]

                        setAppData newCam 778830 "AutoTech"
                        setAppData newCam 778831 baseRoom

                        configureCoronaTechCamera newCam camDist roomDepth isOutside
                        if isOutside do outsideClipCount += 1

                        -- Применяем пресет постобработки (.conf), если включено авто-применение
                        if autoApplyPreset and (doesFileExist presetConfPath) do
                            applyPostprocessConfToCamera newCam presetConfPath

                        addOrUpdateCameraInBatch newCam customFrame:0 customW:camW customH:camH defaultEnabled:r.enabledInBatch
                        append createdList newCam
                    )
                )
            )
        )

        r.savedPrefix = baseRoom
        saveToScene()
        sortBatchRenderQueue()
        refreshBatchRenderUI()
        if createdList.count > 0 then
            refreshPreviewListUI selectCam:createdList[1]
        else
            refreshPreviewListUI()

        return ("Создано Tech-камер для [" + baseRoom + "]: " + (createdList.count as string) + " шт. (за стеной с клиппингом: " + (outsideClipCount as string) + ")")
    ),

    fn shiftStartWallClockwise =
    (
        if activeTechRowIdx < 1 or activeTechRowIdx > rows.count do activeTechRowIdx = 1
        local r = rows[activeTechRowIdx]
        r.startWallOffset = mod (r.startWallOffset + 1) 4
        techStartOffset = r.startWallOffset
        saveToScene()
        refreshTechGeneratorUI()

        local baseRoom = makePrefix r.num r.name
        if baseRoom != "" and isValidNode techSplineNode do
        (
            local hasAutoCams = false
            for c in cameras where (classOf c != Targetobject) and (getAppData c 778830 == "AutoTech") and (stricmp (getAppData c 778831) baseRoom == 0) do
            (
                hasAutoCams = true
                exit
            )
            if hasAutoCams do
            (
                return (generateAutoTechCamerasForRow activeTechRowIdx)
            )
        )
        return ("Стартовая стена сдвинута по часовой стрелке (вариант " + ((techStartOffset + 1) as string) + "/4)")
    ),

    fn onSelectPreviewCam idx =
    (
        if idx < 1 or idx > camListNodes.count do return()
        local c = camListNodes[idx]
        if not (isValidNode c) do return()
        local res = getResolutionForCamera c
        local frm = getFrameForCamera c
        if uiEditName != undefined do uiEditName.Text = c.name
        if uiEditW != undefined do uiEditW.Text = (res[1] as string)
        if uiEditH != undefined do uiEditH.Text = (res[2] as string)
        if uiEditFrame != undefined do uiEditFrame.Text = (frm as string)
    ),

    fn jumpToPreviewCam idx =
    (
        if idx < 1 or idx > camListNodes.count do return ""
        local c = camListNodes[idx]
        if not (isValidNode c) do return "Камера не найдена в сцене!"
        try
        (
            if viewport.numViews > 1 do
            (
                local curType = viewport.getType()
                if curType != #view_camera and curType != #view_persp_user do
                (
                    for v = 1 to viewport.numViews do
                    (
                        local vt = viewport.getType index:v
                        if vt == #view_camera or vt == #view_persp_user do
                        (
                            viewport.activeViewport = v
                            exit
                        )
                    )
                )
            )
            viewport.setCamera c
            select c
            lastActiveCam = c
            syncViewportToCameraResolution c fromRedraw:false
            redrawViews()
            completeRedraw()
        )catch()
        return ("Переключен вид в камеру: " + c.name)
    ),

    fn saveEditedPreviewCam idx newName newW newH newFrame =
    (
        if idx < 1 or idx > camListNodes.count do
        (
            messageBox "Выберите камеру в списке!" title:"Внимание"
            return ""
        )
        local c = camListNodes[idx]
        if not (isValidNode c) do return "Камера была удалена из сцены!"

        local cleanName = trimLeft (trimRight newName)
        cleanName = substituteString cleanName " " "_"
        if cleanName == "" do
        (
            messageBox "Имя камеры не может быть пустым!" title:"Внимание"
            return ""
        )

        local oldName = c.name
        c.name = cleanName

        local isTech = ((findString (toLower cleanName) "_tech") != undefined)
        applyCoronaDOF c isTech
        addOrUpdateCameraInBatch c customFrame:newFrame oldName:oldName customW:newW customH:newH
        sortBatchRenderQueue()
        refreshBatchRenderUI()
        refreshPreviewListUI selectCam:c

        if (viewport.getCamera() == c) do
            syncViewportToCameraResolution c fromRedraw:false

        return ("Обновлена камера: " + cleanName + " [" + (newW as string) + "x" + (newH as string) + ", кадр " + (newFrame as string) + "]")
    ),

    fn replacePreviewCamWithSelected idx =
    (
        if idx < 1 or idx > camListNodes.count do
        (
            messageBox "Сначала выберите строчку в списке камер, которую нужно переназначить!" title:"Внимание"
            return ""
        )
        local oldCam = camListNodes[idx]
        if not (isValidNode oldCam) do return ""

        local newCam = undefined
        for obj in selection where (superClassOf obj == camera and classOf obj != Targetobject) do
        (
            newCam = obj
            exit
        )
        if newCam == undefined do
        (
            messageBox "Выделите во вьюпорте правильную камеру, на которую нужно перенести эту запись!" title:"Внимание"
            return ""
        )
        if newCam == oldCam do
        (
            messageBox "Эта камера уже привязана к данной строчке!" title:"Внимание"
            return ""
        )

        local slotName = oldCam.name
        local res = getResolutionForCamera oldCam
        local frm = getFrameForCamera oldCam
        local isTech = ((findString (toLower slotName) "_tech") != undefined)

        oldCam.name = uniqueName "CoronaCam_Free_"
        newCam.name = slotName

        local vIdx = findBatchViewForCamera oldCam oldName:slotName
        if vIdx > 0 do
        (
            local bView = batchRenderMgr.GetView vIdx
            try(bView.camera = newCam)catch()
        )

        applyCoronaDOF newCam isTech
        addOrUpdateCameraInBatch newCam customFrame:frm oldName:slotName customW:res[1] customH:res[2]
        sortBatchRenderQueue()
        refreshBatchRenderUI()
        refreshPreviewListUI selectCam:newCam

        return ("Заменено! Теперь '" + slotName + "' привязана к новой выделенной камере.")
    ),

    -- Полное удаление камеры из списка И из Batch Render (п.2)
    fn removePreviewCamFromList idx =
    (
        if idx < 1 or idx > camListNodes.count do
        (
            messageBox "Выберите камеру в списке для удаления!" title:"Внимание"
            return ""
        )
        local c = camListNodes[idx]
        local oldName = if (isValidNode c) then c.name else ""

        local delFromScene = queryBox ("Камера '" + oldName + "' будет удалена из Batch Render и списка.\n\nУдалить также саму камеру из 3D-сцены?") title:"Удаление камеры"

        -- 1. Удаляем все соответствующие виды из Batch Render
        for i = batchRenderMgr.numViews to 1 by -1 do
        (
            local v = batchRenderMgr.GetView i
            if (isValidNode c and v.camera == c) or (oldName != "" and (stricmp v.name oldName == 0 or matchPattern v.name pattern:oldName ignoreCase:true)) do
            (
                try(batchRenderMgr.DeleteView i)catch()
            )
        )

        -- 2. Обработка камеры в сцене
        if isValidNode c do
        (
            if delFromScene then
            (
                local tgt = c.target
                try(delete c)catch()
                if isValidNode tgt do try(delete tgt)catch()
            )
            else
            (
                c.name = uniqueName "CoronaCam_Free_"
            )
        )

        sortBatchRenderQueue()
        refreshBatchRenderUI()
        refreshPreviewListUI()
        return ("Удалена из списка и Batch Render: " + oldName)
    ),

    fn assignCameraToRow rowIdx =
    (
        if rowIdx < 1 or rowIdx > rows.count do return ""
        local r = rows[rowIdx]
        local baseRoom = makePrefix r.num r.name
        if baseRoom == "" do
        (
            messageBox ("Заполните номер и название комнаты в строке " + (rowIdx as string) + "!") title:"Внимание"
            return ""
        )

        local selCam = undefined
        for obj in selection where (superClassOf obj == camera and classOf obj != Targetobject) do
        (
            selCam = obj
            exit
        )
        if selCam == undefined and (viewport.getCamera() != undefined) do
        (
            selCam = viewport.getCamera()
        )

        if selCam == undefined do
        (
            local q = queryBox "Камера не выделена.\nСоздать новую CoronaCamera из текущего активного вида и сразу назначить её этой комнате?" title:"Создание камеры"
            if not q do return ""
            try
            (
                local tm = inverse(viewport.getTM())
                if (execute "CoronaCam") != undefined then
                    selCam = CoronaCam transform:tm isSelected:true
                else
                    selCam = Physical transform:tm isSelected:true
                viewport.setCamera selCam
            )
            catch
            (
                messageBox "Не удалось создать камеру. Перейдите в перспективный вид (клавиша P)." title:"Ошибка"
                return ""
            )
        )

        local isTech = (r.type == 1)
        local oldName = selCam.name
        local searchPrefix = if isTech then (baseRoom + "_Tech_") else (baseRoom + "_")

        local alreadyRegisteredSameType = false
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if v.camera == selCam and (stricmp v.name selCam.name == 0) do
            (
                if isTech then
                (
                    if matchPattern selCam.name pattern:(searchPrefix + "*") ignoreCase:true do alreadyRegisteredSameType = true
                )
                else
                (
                    if (matchPattern selCam.name pattern:(searchPrefix + "*") ignoreCase:true) and not (matchPattern selCam.name pattern:(baseRoom + "_Tech_*") ignoreCase:true) do
                        alreadyRegisteredSameType = true
                )
            )
        )

        local newCamName = selCam.name
        if not alreadyRegisteredSameType do
        (
            local nextNum = getNextShotNumber baseRoom isTech ignoreCam:selCam
            newCamName = if isTech then
                (baseRoom + "_Tech_" + (nextNum as string))
            else
                (baseRoom + "_" + (nextNum as string))
            freeNameFromUnassignedClones newCamName ignoreCam:selCam
            selCam.name = newCamName
        )

        -- Применяем ограничение по широкой стороне (п.4)
        local clampedRes = clampToMaxDimension r.width r.height
        r.savedPrefix = baseRoom
        r.savedW = clampedRes[1]
        r.savedH = clampedRes[2]
        saveToScene()

        applyCoronaDOF selCam isTech

        -- Применяем пресет постобработки (.conf), если включено авто-применение
        if autoApplyPreset and (doesFileExist presetConfPath) do
            applyPostprocessConfToCamera selCam presetConfPath

        addOrUpdateCameraInBatch selCam oldName:oldName customW:clampedRes[1] customH:clampedRes[2] defaultEnabled:r.enabledInBatch
        sortBatchRenderQueue()
        refreshBatchRenderUI()
        refreshPreviewListUI selectCam:selCam

        if (viewport.getCamera() == selCam) do
        (
            syncViewportToCameraResolution selCam fromRedraw:false
        )

        local frameLabel = if isTech then "кадр 0" else ("кадр " + (artFrame as string))
        return ("Назначена: " + newCamName + " [" + (clampedRes[1] as string) + "x" + (clampedRes[2] as string) + ", " + frameLabel + "]")
    ),

    fn applyRoomChanges =
    (
        local updatedCount = 0
        for i = 1 to rows.count do
        (
            local r = rows[i]
            local newPrefix = makePrefix r.num r.name
            local oldPrefix = if r.savedPrefix != "" then r.savedPrefix else newPrefix

            if newPrefix != "" do
            (
                local nameChanged = (oldPrefix != "" and (stricmp oldPrefix newPrefix != 0))
                if nameChanged do
                (
                    local matchingCams = for c in cameras where (classOf c != Targetobject) and (matchPattern c.name pattern:(oldPrefix + "_*") ignoreCase:true) collect c
                    for c in matchingCams do
                    (
                        local oldCamName = c.name
                        local suffix = substring oldCamName (oldPrefix.count + 1) -1
                        c.name = newPrefix + suffix
                        addOrUpdateCameraInBatch c oldName:oldCamName defaultEnabled:r.enabledInBatch
                        updatedCount += 1
                    )
                )
                r.savedPrefix = newPrefix
                r.savedW = r.width
                r.savedH = r.height
            )
        )

        saveToScene()
        sortBatchRenderQueue()
        refreshTechGeneratorUI()
        refreshBatchRenderUI()
        refreshPreviewListUI()

        if (viewport.getCamera() != undefined) do
            syncViewportToCameraResolution (viewport.getCamera()) fromRedraw:false

        return ("Изменения сохранены! Переименовано камер: " + (updatedCount as string))
    ),

    cBg = color 36 31 27, cPanel = color 44 38 33, cCard = color 54 46 40,
    cInput = color 28 24 21, cText = color 238 228 214, cSub = color 168 152 136,
    cAccent = color 224 138 74, cAccentText = color 30 22 16, cLine = color 74 63 54,
    cOk = color 130 196 112, cErr = color 226 92 80,

    fn uiDC c = ((dotNetClass "System.Drawing.Color").FromArgb 255 (c.r as integer) (c.g as integer) (c.b as integer)),
    fn uiPt x y = (dotNetObject "System.Drawing.Point" (x as integer) (y as integer)),
    fn uiSz w h = (dotNetObject "System.Drawing.Size" (w as integer) (h as integer)),
    fn uiPlace ctl x y w h = (ctl.Location = uiPt x y; ctl.Size = uiSz (amax 1 w) (amax 1 h)),
    fn uiHand = ((dotNetClass "System.Windows.Forms.Cursors").Hand),
    fn uiFont s bold:false = (
        if g_CB_FontCache == undefined do g_CB_FontCache = Dictionary #string
        local k = (s as string) + (if bold then "b" else "r")
        local f = if (HasDictValue g_CB_FontCache k) then (GetDictValue g_CB_FontCache k) else undefined
        if f != undefined do (try(f.GetHeight())catch(f = undefined))
        if f == undefined do (
            local fs = dotNetClass "System.Drawing.FontStyle"
            f = if bold then (dotNetObject "System.Drawing.Font" "Segoe UI" (s as float) fs.Bold) else (dotNetObject "System.Drawing.Font" "Segoe UI" (s as float))
            PutDictValue g_CB_FontCache k f
        )
        f
    ),

    fn uiRound ctl r = (
        local w = ctl.Width, h = ctl.Height
        if w < 4 or h < 4 do return undefined
        local gp = dotNetObject "System.Drawing.Drawing2D.GraphicsPath"
        if r <= 0 then gp.AddEllipse 0 0 w h
        else (
            local d = amin (r * 2) (amin w h)
            gp.AddArc 0 0 d d 180.0 90.0
            gp.AddArc (w - d - 1) 0 d d 270.0 90.0
            gp.AddArc (w - d - 1) (h - d - 1) d d 0.0 90.0
            gp.AddArc 0 (h - d - 1) d d 90.0 90.0
            gp.CloseFigure()
        )
        local rgn = dotNetObject "System.Drawing.Region" gp
        if g_CB_Regions == undefined do g_CB_Regions = #()
        append g_CB_Regions rgn
        try(ctl.Region = rgn)catch()
        gp.Dispose()
    ),

    fn mkPanel parent bc = (
        local p = dotNetObject "System.Windows.Forms.Panel"
        p.BackColor = uiDC bc
        if parent != undefined do parent.Controls.Add p
        p
    ),

    fn mkLbl parent txt fsz fore bold:false align:#left = (
        local l = dotNetObject "System.Windows.Forms.Label"
        l.UseCompatibleTextRendering = false
        l.AutoSize = false
        l.AutoEllipsis = false
        l.Text = txt
        l.Font = uiFont fsz bold:bold
        l.ForeColor = uiDC fore
        l.BackColor = (dotNetClass "System.Drawing.Color").Transparent
        local CA = dotNetClass "System.Drawing.ContentAlignment"
        l.TextAlign = if align == #center then CA.MiddleCenter else if align == #right then CA.MiddleRight else CA.MiddleLeft
        if parent != undefined do parent.Controls.Add l
        l
    ),

    fn mkBtn parent txt bc fore tagStr bold:false fsz:9.0 rad:8 = (
        local b = mkLbl parent txt fsz fore bold:bold align:#center
        b.BackColor = uiDC bc
        b.Cursor = uiHand()
        b.Tag = tagStr
        dotNet.addEventHandler b "Click" CBH_onCmd
        dotNet.setLifetimeControl b #dotnet
        b
    ),

    fn mkInp parent txt tagStr x y w h align:#left keep:true = (
        local wrap = mkPanel parent cInput
        uiPlace wrap x y w h
        uiRound wrap 6
        local tb = dotNetObject "System.Windows.Forms.TextBox"
        tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
        tb.BackColor = uiDC cInput
        tb.ForeColor = uiDC cText
        tb.Font = uiFont 8.5
        tb.Text = txt
        tb.Tag = tagStr
        if align == #right do tb.TextAlign = (dotNetClass "System.Windows.Forms.HorizontalAlignment").Right
        if align == #center do tb.TextAlign = (dotNetClass "System.Windows.Forms.HorizontalAlignment").Center
        uiPlace tb 5 4 (w - 10) (h - 6)
        wrap.Controls.Add tb
        dotNet.addEventHandler tb "Enter" CBH_onFocusIn
        dotNet.addEventHandler tb "GotFocus" CBH_onFocusIn
        dotNet.addEventHandler tb "MouseDown" CBH_onFocusIn
        dotNet.addEventHandler tb "Leave" CBH_onFocusOut
        dotNet.addEventHandler tb "LostFocus" CBH_onInpLost
        dotNet.addEventHandler tb "KeyDown" CBH_onInpKey
        dotNet.setLifetimeControl tb #dotnet
        if keep do append uiAllInputs tb
        tb
    ),

    fn mkTog parent txt tagStr x y w h init = (
        local p = mkPanel parent cPanel
        uiPlace p x y w h
        p.Cursor = uiHand()
        p.Tag = tagStr
        local bx = mkLbl p (if init then "✓" else "") 8.5 cAccentText bold:true align:#center
        bx.BackColor = uiDC (if init then cAccent else cInput)
        uiPlace bx 0 ((h - 18) / 2) 18 18
        uiRound bx 5
        bx.Tag = tagStr
        local lb = mkLbl p txt 8.5 (if init then cText else cSub)
        uiPlace lb 24 0 (w - 24) h
        lb.Tag = tagStr
        for c in #(p, bx, lb) do (
            dotNet.addEventHandler c "Click" CBH_onTog
            dotNet.setLifetimeControl c #dotnet
        )
        p
    ),

    fn setTogUI p st = (
        if p == undefined do return undefined
        local bx = p.Controls.Item[0]
        local lb = p.Controls.Item[1]
        bx.BackColor = uiDC (if st then cAccent else cInput)
        bx.Text = if st then "✓" else ""
        lb.ForeColor = uiDC (if st then cText else cSub)
    ),

    fn switchTab idx = (
        activeTab = idx
        for i = 1 to uiTabBtns.count do (
            uiTabBtns[i].BackColor = uiDC (if i == activeTab then cAccent else cCard)
            uiTabBtns[i].ForeColor = uiDC (if i == activeTab then cAccentText else cText)
        )
        for i = 1 to uiTabs.count do (
            uiTabs[i].Visible = (i == activeTab)
        )
    ),

    fn syncRoomCheckboxesFromBatch = (
        if batchRenderMgr.numViews == 0 do return()
        for r in rows do (
            local baseRoom = makePrefix r.num r.name
            if baseRoom != "" do (
                local hasViews = false
                local anyEnabled = false
                for i = 1 to batchRenderMgr.numViews do (
                    local v = batchRenderMgr.GetView i
                    local vName = if (isValidNode v.camera) then v.camera.name else v.name
                    local parsed = this.parseCameraName vName
                    if (stricmp parsed[5] baseRoom == 0) or (matchPattern vName pattern:(baseRoom + "_*") ignoreCase:true) do (
                        hasViews = true
                        if v.enabled do anyEnabled = true
                    )
                )
                if hasViews do r.enabledInBatch = anyEnabled
            )
        )
    ),

    fn updateRoomCheckboxesUI = (
        for i = 1 to rows.count do (
            if i <= uiRoomCtrls.count do (
                local chk = uiRoomCtrls[i][1]
                local st = rows[i].enabledInBatch
                chk.BackColor = uiDC (if st then cAccent else cInput)
                chk.Text = if st then "✓" else ""
            )
        )
    ),

    fn deleteRoomRow idx = (
        if idx < 1 or idx > rows.count do return ""
        local r = rows[idx]
        local baseRoom = makePrefix r.num r.name
        local labelRoom = if baseRoom != "" then baseRoom else ("Строка " + (idx as string))

        if not (queryBox ("Удалить комнату '" + labelRoom + "' из списка?") title:"Удаление комнаты") do return ""

        if baseRoom != "" do (
            local roomCams = #()
            for c in cameras where (classOf c != Targetobject) do (
                local parsed = this.parseCameraName c.name
                if (stricmp parsed[5] baseRoom == 0) or (matchPattern c.name pattern:(baseRoom + "_*") ignoreCase:true) do (
                    append roomCams c
                )
            )
            local hasViews = false
            for i = 1 to batchRenderMgr.numViews do (
                local v = batchRenderMgr.GetView i
                local vName = if (isValidNode v.camera) then v.camera.name else v.name
                local parsed = this.parseCameraName vName
                if (stricmp parsed[5] baseRoom == 0) or (matchPattern vName pattern:(baseRoom + "_*") ignoreCase:true) do hasViews = true
            )

            if roomCams.count > 0 or hasViews do (
                if queryBox ("Удалить также присвоенные комнате '" + baseRoom + "' камеры (" + (roomCams.count as string) + " шт.) из сцены и Batch Render?") title:"Удаление камер комнаты" do (
                    for i = batchRenderMgr.numViews to 1 by -1 do (
                        local v = batchRenderMgr.GetView i
                        local vName = if (isValidNode v.camera) then v.camera.name else v.name
                        local parsed = this.parseCameraName vName
                        if (stricmp parsed[5] baseRoom == 0) or (matchPattern vName pattern:(baseRoom + "_*") ignoreCase:true) do (
                            try(batchRenderMgr.DeleteView i)catch()
                        )
                    )
                    for c in roomCams where isValidNode c do (
                        local tgt = undefined
                        try(if isProperty c #target do tgt = c.target)catch()
                        try(delete c)catch()
                        if isValidNode tgt do try(delete tgt)catch()
                    )
                )
            )
        )

        if rows.count > 1 then (
            deleteItem rows idx
        ) else (
            rows[1].num = ""
            rows[1].name = ""
            rows[1].savedPrefix = ""
            rows[1].splineHandle = 0
        )
        if activeTechRowIdx > rows.count do activeTechRowIdx = rows.count
        if activeTechRowIdx < 1 do activeTechRowIdx = 1

        this.saveToScene()
        this.rebuildRoomRows()
        this.refreshTechGeneratorUI()
        this.refreshBatchRenderUI()
        this.refreshPreviewListUI()
        return ("Удалена комната: " + labelRoom)
    ),

    fn rebuildRoomRows = (
        if uiRoomPanel == undefined do return undefined
        uiRoomPanel.Controls.Clear()
        uiRoomCtrls = #()
        if rows.count < 1 do initEmptyRows()

        for i = 1 to rows.count do (
            local r = rows[i]
            local ry = (i - 1) * 28 + 2
            local rp = mkPanel uiRoomPanel cPanel
            uiPlace rp 0 ry 556 26

            -- Чекбокс Вкл
            local chk = mkLbl rp (if r.enabledInBatch then "✓" else "") 8.5 cAccentText bold:true align:#center
            chk.BackColor = uiDC (if r.enabledInBatch then cAccent else cInput)
            chk.Cursor = uiHand()
            chk.Tag = "r_en:" + (i as string)
            uiPlace chk 2 4 18 18
            uiRound chk 5
            dotNet.addEventHandler chk "Click" CBH_onRoomAct
            dotNet.setLifetimeControl chk #dotnet

            -- №
            local tNum = mkInp rp r.num ("r_num:" + (i as string)) 24 2 34 22 align:#center keep:false
            -- Название
            local tName = mkInp rp r.name ("r_name:" + (i as string)) 62 2 126 22 keep:false
            -- Тип (tech / art)
            local bType = mkBtn rp (if r.type == 2 then "art" else "tech") cInput cText ("r_type:" + (i as string)) fsz:8.0
            uiPlace bType 192 2 48 22; uiRound bType 6

            -- Ш x В
            local tW = mkInp rp (r.width as string) ("r_w:" + (i as string)) 244 2 44 22 align:#right keep:false
            local bSw = mkBtn rp "⇄" cCard cText ("r_swap:" + (i as string)) fsz:8.5
            uiPlace bSw 290 2 20 22; uiRound bSw 5
            local tH = mkInp rp (r.height as string) ("r_h:" + (i as string)) 312 2 44 22 align:#right keep:false

            -- Присвоить / AutoTech / Удалить
            local bAs = mkBtn rp "Присвоить" cCard cText ("r_assign:" + (i as string)) fsz:8.0
            uiPlace bAs 360 2 68 22; uiRound bAs 6
            local bAu = mkBtn rp "AutoTech" cAccent cAccentText ("r_auto:" + (i as string)) bold:true fsz:7.5
            uiPlace bAu 432 2 62 22; uiRound bAu 6
            local bDel = mkBtn rp "✕" cCard cErr ("r_del:" + (i as string)) bold:true fsz:8.5
            uiPlace bDel 498 2 26 22; uiRound bDel 6
            try(
                local tt = dotNetObject "System.Windows.Forms.ToolTip"
                tt.SetToolTip bAs "Присвоить выделенную или активную камеру этой комнате"
                tt.SetToolTip bAu "AutoTech: автоматически создать/обновить Tech-камеры по замкнутому сплайну для этой комнаты"
                tt.SetToolTip bDel "Удалить комнату (с запросом удаления присвоенных камер)"
                dotNet.setLifetimeControl tt #dotnet
            )catch()

            append uiRoomCtrls #(chk, tNum, tName, bType, tW, tH)
        )
    ),

    -- ==================== РЕНДЕРЫ В TELEGRAM (DESKTOP AUTOMATION) ====================
    fn tgGetDataRoot = (
        local lad = (dotNetClass "System.Environment").GetEnvironmentVariable "LOCALAPPDATA"
        if lad == undefined or lad == "" do lad = getDir #userScripts
        local root = lad + "\\PostRenderManager"
        if not (doesDirectoryExist root) do try(makeDir root all:true)catch()
        root
    ),

    fn tgGetHelperDir = (
        local base = getFilenamePath (if scriptSourcePath != "" then scriptSourcePath else getSourceFileName())
        base + "tg\\"
    ),

    fn tgQuoteArg s = ("\"" + (s as string) + "\""),

    fn tgWriteText path val = (
        try (
            local enc = dotNetObject "System.Text.UTF8Encoding" false
            (dotNetClass "System.IO.File").WriteAllText path (val as string) enc
        )catch()
    ),

    fn tgReadText path = (
        if doesFileExist path then (
            try (
                local enc = dotNetObject "System.Text.UTF8Encoding" false
                ((dotNetClass "System.IO.File").ReadAllText path enc) as string
            )catch("")
        ) else ""
    ),

    fn tgDeleteFile path = (
        try(if doesFileExist path do (dotNetClass "System.IO.File").Delete path)catch()
    ),

    fn tgLog message = (
        try (
            local logP = (this.tgGetDataRoot()) + "\\PostRenderManager.log"
            local line = "[" + ((dotNetClass "System.DateTime").Now.ToString "yyyy-MM-dd HH:mm:ss") + "] " + (message as string) + "\r\n"
            local enc = dotNetObject "System.Text.UTF8Encoding" false
            (dotNetClass "System.IO.File").AppendAllText logP line enc
        )catch()
    ),

    fn tgLoadPasscode = (
        local pth = (this.tgGetDataRoot()) + "\\tg_passcode.dat"
        tgPasscode = ""
        if doesFileExist pth do (
            try (
                dotNet.loadAssembly "System.Security"
                local b64 = trimRight (trimLeft (this.tgReadText pth))
                if b64 != "" do (
                    local conv = dotNetClass "System.Convert"
                    local encBytes = conv.FromBase64String b64
                    local pd = dotNetClass "System.Security.Cryptography.ProtectedData"
                    local scope = (dotNetClass "System.Security.Cryptography.DataProtectionScope").CurrentUser
                    local plainBytes = pd.Unprotect encBytes undefined scope
                    local utf8 = dotNetObject "System.Text.UTF8Encoding" false
                    tgPasscode = utf8.GetString plainBytes
                )
            )catch(tgPasscode = "")
        )
        tgPasscode
    ),

    fn tgSavePasscode passStr = (
        local pth = (this.tgGetDataRoot()) + "\\tg_passcode.dat"
        tgPasscode = if passStr != undefined then passStr else ""
        if tgPasscode == "" then (
            this.tgDeleteFile pth
            return true
        )
        try (
            dotNet.loadAssembly "System.Security"
            local utf8 = dotNetObject "System.Text.UTF8Encoding" false
            local plainBytes = utf8.GetBytes tgPasscode
            local pd = dotNetClass "System.Security.Cryptography.ProtectedData"
            local scope = (dotNetClass "System.Security.Cryptography.DataProtectionScope").CurrentUser
            local encBytes = pd.Protect plainBytes undefined scope
            local conv = dotNetClass "System.Convert"
            local b64 = conv.ToBase64String encBytes
            this.tgWriteText pth b64
            true
        )catch(false)
    ),

    fn tgLoadPrefs = (
        local root = this.tgGetDataRoot()
        tgTargetChat = trimRight (trimLeft (this.tgReadText (root + "\\desktop_target_chat.txt")))
        this.tgLoadPasscode()
        local iniP = root + "\\cl_tg_prefs.ini"
        if doesFileExist iniP do (
            local vSend = getINISetting iniP "Telegram" "sendEnabled"
            if vSend != "" do tgSendEnabled = (vSend == "1" or vSend == "true")
            local vAct = (getINISetting iniP "Telegram" "selectedAction") as integer
            if vAct != undefined and vAct >= 1 and vAct <= 3 do tgSelectedAction = vAct
            local vSave = getINISetting iniP "Telegram" "saveBeforeClose"
            if vSave != "" do tgSaveBeforeClose = (vSave == "1" or vSave == "true")
            local vGrp = getINISetting iniP "Telegram" "groupByRoom"
            if vGrp != "" do tgGroupByRoom = (vGrp == "1" or vGrp == "true")
            local vMode = (getINISetting iniP "Telegram" "sendMode") as integer
            if vMode != undefined and vMode >= 1 and vMode <= 2 do tgSendMode = vMode
        )
    ),

    fn tgSavePrefs = (
        local root = this.tgGetDataRoot()
        local cleanChat = trimRight (trimLeft tgTargetChat)
        if cleanChat != "" and (findString cleanChat "\"") == undefined do (
            this.tgWriteText (root + "\\desktop_target_chat.txt") cleanChat
        )
        local iniP = root + "\\cl_tg_prefs.ini"
        try (
            setINISetting iniP "Telegram" "sendEnabled" (if tgSendEnabled then "1" else "0")
            setINISetting iniP "Telegram" "selectedAction" (tgSelectedAction as string)
            setINISetting iniP "Telegram" "saveBeforeClose" (if tgSaveBeforeClose then "1" else "0")
            setINISetting iniP "Telegram" "groupByRoom" (if tgGroupByRoom then "1" else "0")
            setINISetting iniP "Telegram" "sendMode" (tgSendMode as string)
        )catch()
    ),

    fn tgSetTimerActive state = (
        try (
            if rol_CoronaAutoTechMgr != undefined and rol_CoronaAutoTechMgr.isDisplayed do
                rol_CoronaAutoTechMgr.tmTgPoll.active = state
        )catch()
    ),

    fn tgUpdateUI = (
        if uiBtnTgStart != undefined do (
            uiBtnTgStart.Text = if tgSendEnabled then "ЗАПУСТИТЬ BATCH → В TELEGRAM" else "ЗАПУСТИТЬ BATCH (БЕЗ TELEGRAM)"
        )
        if uiBtnTgAction != undefined do (
            local idx = if tgSelectedAction >= 1 and tgSelectedAction <= 3 then tgSelectedAction else 1
            uiBtnTgAction.Text = tgActionLabels[idx] + " ▾"
        )
        if uiBtnTgSendMode != undefined do (
            local mIdx = if tgSendMode >= 1 and tgSendMode <= 2 then tgSendMode else 1
            uiBtnTgSendMode.Text = tgSendModeLabels[mIdx] + " ▾"
        )
    ),

    fn tgValidateChat showMsg:true = (
        if uiTgChat != undefined do tgTargetChat = trimRight (trimLeft uiTgChat.Text)
        if tgTargetChat == "" then (
            if showMsg do messageBox "Укажите точное название чата, как оно отображается в Telegram Desktop!" title:"Рендеры в Telegram"
            return false
        )
        if (findString tgTargetChat "\"") != undefined then (
            if showMsg do messageBox "Уберите двойные кавычки из названия чата." title:"Рендеры в Telegram"
            return false
        )
        this.tgSavePrefs()
        true
    ),

    fn tgLaunchHelper mode extraArgs:"" = (
        local autoPath = (this.tgGetHelperDir()) + "TelegramDesktopAutomation.ps1"
        if not (doesFileExist autoPath) do (
            messageBox ("Не найден скрипт TelegramDesktopAutomation.ps1:\n" + autoPath) title:"Рендеры в Telegram"
            return false
        )
        if not (this.tgValidateChat showMsg:true) do return false
        local statusP = (this.tgGetDataRoot()) + "\\status.txt"
        local args = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " + (this.tgQuoteArg autoPath) +
                     " -Mode " + mode +
                     " -TargetChatName " + (this.tgQuoteArg tgTargetChat) +
                     " -StatusPath " + (this.tgQuoteArg statusP) + " " + extraArgs
        shellLaunch "powershell.exe" args
        true
    ),

    fn tgOpenApp = (
        try(shellLaunch "explorer.exe" "tg://"; true)catch(false)
    ),

    fn tgGetOutputPaths = (
        local paths = #()
        local supported = #(".jpg", ".jpeg", ".png", ".tif", ".tiff", ".exr", ".cxr")
        local cnt = 0
        try(cnt = batchRenderMgr.numViews)catch(cnt = 0)
        for i = 1 to cnt do (
            local v = undefined
            try(v = batchRenderMgr.GetView i)catch()
            if v != undefined do (
                local en = false
                local outP = ""
                try(en = v.enabled)catch()
                try(outP = v.outputFilename as string)catch(outP = "")
                outP = trimRight (trimLeft outP)
                if en and outP != "" do (
                    local ext = toLower (getFilenameType outP)
                    if (findItem supported ext) > 0 do (
                        try (
                            if not ((dotNetClass "System.IO.Path").IsPathRooted outP) then (
                                if maxFilePath != "" then outP = maxFilePath + "\\" + outP
                                else outP = (dotNetClass "System.IO.Path").GetFullPath outP
                            ) else outP = (dotNetClass "System.IO.Path").GetFullPath outP
                        )catch()
                        if (findItem paths outP) == 0 do append paths outP
                    )
                )
            )
        )
        paths
    ),

    fn tgNormalizeStem stem = (
        local s = toLower (stem as string)
        for ch in #("_", "-", " ", ".", "(", ")", "[", "]") do s = substituteString s ch ""
        s
    ),

    fn tgGetSearchDirectories expectedPaths = (
        local dirs = #()
        for p in expectedPaths do (
            local d = ""
            try(d = (dotNetClass "System.IO.Path").GetDirectoryName p as string)catch()
            if d != "" and (dotNetClass "System.IO.Directory").Exists d and (findItem dirs d) == 0 do append dirs d
        )
        if maxFilePath != "" and (dotNetClass "System.IO.Directory").Exists maxFilePath and (findItem dirs maxFilePath) == 0 do append dirs maxFilePath
        local rOut = ""
        try(rOut = rendOutputFilename as string)catch()
        if rOut != "" do (
            local rd = ""
            try(rd = (dotNetClass "System.IO.Path").GetDirectoryName rOut as string)catch()
            if rd != "" and (dotNetClass "System.IO.Directory").Exists rd and (findItem dirs rd) == 0 do append dirs rd
        )
        dirs
    ),

    fn tgIsRecentFile path newerThan:undefined = (
        if newerThan == undefined then true
        else (
            local recent = false
            try (
                local fi = dotNetObject "System.IO.FileInfo" path
                fi.Refresh()
                local startUtc = newerThan.ToUniversalTime()
                local writeUtc = fi.LastWriteTimeUtc
                local diff = writeUtc.Subtract startUtc
                recent = (diff.TotalSeconds >= -5.0)
            )catch()
            recent
        )
    ),

    fn tgFrameSuffixIsValid suffix = (
        local valid = (suffix != undefined and suffix.count >= 4)
        if valid do (
            for i = 1 to suffix.count do (
                if (findString "0123456789" (substring suffix i 1)) == undefined do valid = false
            )
        )
        valid
    ),

    fn tgOutputStemMatches expectedNorm candidateNorm = (
        if expectedNorm == candidateNorm then true
        else if expectedNorm == "" or candidateNorm.count <= expectedNorm.count then false
        else (
            local pref = substring candidateNorm 1 expectedNorm.count
            local suf = substring candidateNorm (expectedNorm.count + 1) (candidateNorm.count - expectedNorm.count)
            (pref == expectedNorm) and (this.tgFrameSuffixIsValid suf)
        )
    ),

    fn tgResolveOneOutput expectedPath searchDirs newerThan:undefined = (
        local resolved = ""
        local fileClass = dotNetClass "System.IO.File"
        local expectedStem = ""
        local expectedExt = toLower (getFilenameType expectedPath)
        try(expectedStem = (dotNetClass "System.IO.Path").GetFileNameWithoutExtension expectedPath as string)catch()
        local expectedNorm = this.tgNormalizeStem expectedStem

        try (
            if fileClass.Exists expectedPath do (
                local fi = dotNetObject "System.IO.FileInfo" expectedPath
                fi.Refresh()
                if fi.Length > 0 and (this.tgIsRecentFile expectedPath newerThan:newerThan) do resolved = expectedPath
            )
        )catch()

        if resolved == "" do (
            local supported = #(".jpg", ".jpeg", ".png", ".tif", ".tiff", ".exr", ".cxr")
            local bestScore = -999
            for d in searchDirs do (
                local files = #()
                try(files = (dotNetClass "System.IO.Directory").GetFiles d)catch(files = #())
                for f in files do (
                    local cand = f as string
                    local ext = toLower (getFilenameType cand)
                    if (findItem supported ext) > 0 do (
                        local candStem = ""
                        try(candStem = (dotNetClass "System.IO.Path").GetFileNameWithoutExtension cand as string)catch()
                        local candNorm = this.tgNormalizeStem candStem
                        if (this.tgOutputStemMatches expectedNorm candNorm) and (this.tgIsRecentFile cand newerThan:newerThan) do (
                            try (
                                local fi = dotNetObject "System.IO.FileInfo" cand
                                fi.Refresh()
                                if fi.Length > 0 do (
                                    local sc = 0
                                    if candNorm == expectedNorm then sc = 100
                                    else (
                                        local suf = substring candNorm (expectedNorm.count + 1) (candNorm.count - expectedNorm.count)
                                        sc = if suf == "0000" then 80 else 60
                                    )
                                    if ext == expectedExt do sc += 20
                                    if sc > bestScore do (bestScore = sc; resolved = cand)
                                )
                            )catch()
                        )
                    )
                )
            )
        )
        resolved
    ),

    fn tgResolveExpectedFiles expectedPaths newerThan:undefined = (
        local dirs = this.tgGetSearchDirectories expectedPaths
        local resolved = #()
        local missing = #()
        for p in expectedPaths do (
            local actual = this.tgResolveOneOutput p dirs newerThan:newerThan
            append resolved actual
            if actual == "" do append missing p
        )
        #(resolved, missing, dirs)
    ),

    fn tgFormatDiscoveryReport missing dirs = (
        local rep = "Не удалось автоматически найти все выходные рендеры.\n\n"
        if missing.count > 0 do (
            rep += "Не найдены или не обновлены:\n"
            for p in missing do rep += "• " + p + "\n"
        )
        rep += "\nПроверенные папки:\n"
        if dirs.count == 0 then rep += "• Папки не определены.\n"
        else for d in dirs do rep += "• " + d + "\n"
        rep += "\nПроверьте пути Output Filename в Batch Render."
        rep
    ),

    fn tgCaptureBaselines = (
        tgBaselineSizes = #(); tgBaselineTicks = #()
        tgPreviousSizes = #(); tgPreviousTicks = #(); tgStableCounts = #()
        local fc = dotNetClass "System.IO.File"
        for p in tgExpectedFiles do (
            local oldSz = -1; local oldTk = -1
            if fc.Exists p do (
                try (
                    local fi = dotNetObject "System.IO.FileInfo" p
                    fi.Refresh()
                    oldSz = fi.Length
                    oldTk = fi.LastWriteTimeUtc.Ticks
                )catch()
            )
            append tgBaselineSizes oldSz; append tgBaselineTicks oldTk
            append tgPreviousSizes -2; append tgPreviousTicks -2; append tgStableCounts 0
        )
    ),

    fn tgSaveExpectedList = (
        local data = ""
        for p in tgExpectedFiles do data += p + "\r\n"
        this.tgWriteText ((this.tgGetDataRoot()) + "\\expected_files.txt") data
    ),

    fn tgLoadExpectedList = (
        local res = #()
        local pth = (this.tgGetDataRoot()) + "\\expected_files.txt"
        if doesFileExist pth do (
            local lines = filterString (this.tgReadText pth) "\n"
            for ln in lines do (
                local p = trimRight (trimLeft ln)
                if p != "" and (findItem res p) == 0 do append res p
            )
        )
        if res.count == 0 and tgExpectedFiles.count > 0 do (
            for p in tgExpectedFiles do if (findItem res p) == 0 do append res p
        )
        res
    ),

    fn tgGetFileProblems paths = (
        local missing = #(); local emptyF = #()
        local fc = dotNetClass "System.IO.File"
        for p in paths do (
            local ex = false
            try(ex = fc.Exists p)catch()
            if not ex then append missing p
            else (
                local sz = 0
                try(local fi = dotNetObject "System.IO.FileInfo" p; fi.Refresh(); sz = fi.Length)catch()
                if sz <= 0 do append emptyF p
            )
        )
        #(missing, emptyF)
    ),

    fn tgResolveRoomLabelForFile filePath = (
        local fnOnly = filenameFromPath filePath
        local bestPref = ""
        for r in rows do (
            local pref = makePrefix r.num r.name
            if pref != "" do (
                if (matchPattern fnOnly pattern:(pref + "_*") ignoreCase:true) or (matchPattern fnOnly pattern:(pref + ".*") ignoreCase:true) do (
                    if pref.count > bestPref.count do bestPref = pref
                )
            )
        )
        bestPref
    ),

    fn tgStartSending = (
        local probs = this.tgGetFileProblems tgExpectedFiles
        if tgExpectedFiles.count == 0 or probs[1].count > 0 or probs[2].count > 0 do (
            tgPhase = #error
            local msg = "Отправка остановлена: обнаружены отсутствующие или пустые файлы рендеров."
            this.tgLog msg
            this.setStatus msg kind:#err
            messageBox msg title:"Рендеры в Telegram"
            return false
        )
        local root = this.tgGetDataRoot()
        local manP = root + "\\render_manifest.txt"
        local statP = root + "\\status.txt"
        local manifest = ""
        if tgGroupByRoom then (
            -- Группируем по префиксам комнат (в порядке таблицы комнат)
            local usedIdx = #{}
            for r in rows do (
                local pref = makePrefix r.num r.name
                if pref != "" do (
                    for i = 1 to tgExpectedFiles.count do (
                        if not usedIdx[i] do (
                            local lbl = this.tgResolveRoomLabelForFile tgExpectedFiles[i]
                            if (stricmp lbl pref) == 0 do (
                                manifest += "GROUP|" + pref + "|" + tgExpectedFiles[i] + "\r\n"
                                usedIdx[i] = true
                            )
                        )
                    )
                )
            )
            -- Оставшиеся файлы без совпадения с комнатой
            for i = 1 to tgExpectedFiles.count do (
                if not usedIdx[i] do (
                    manifest += "GROUP||" + tgExpectedFiles[i] + "\r\n"
                )
            )
        ) else (
            for p in tgExpectedFiles do manifest += p + "\r\n"
        )
        this.tgWriteText manP manifest
        this.tgDeleteFile statP
        this.tgLog ("Starting Telegram upload for " + (tgExpectedFiles.count as string) + " file(s).")

        local sceneLbl = if maxFileName != "" then maxFileName else "Untitled.max"
        local modeArg = if tgSendMode == 2 then "Photos" else "Files"
        local args = "-ManifestPath " + (this.tgQuoteArg manP) +
                     " -SceneName " + (this.tgQuoteArg sceneLbl) +
                     " -DurationSeconds " + (tgBatchDurationSeconds as string) +
                     " -SendMode " + modeArg
        if this.tgLaunchHelper "Send" extraArgs:args then (
            tgPhase = #sending
            this.setStatus "Рендеры готовы. Отправляю файлы через Telegram Desktop..." kind:#ok
            true
        ) else (
            tgPhase = #error
            this.setStatus "Не удалось запустить отправку в Telegram Desktop." kind:#err
            false
        )
    ),

    fn tgRunPostAction = (
        if tgSelectedAction == 1 do (
            tgPhase = #complete
            local msg = if tgSendEnabled then "Рендеры отправлены в Telegram! 3ds Max оставлен открытым." else "Batch Render завершён (без отправки в Telegram)."
            this.tgLog msg
            this.setStatus msg kind:#ok
            return true
        )

        if tgSaveBeforeClose then (
            local targetFile = if maxFileName != "" then (maxFilePath + "\\" + maxFileName) else (getMAXSaveFileName())
            if targetFile == undefined or targetFile == "" do (
                tgPhase = #complete
                local msg = "Закрытие отменено: путь сохранения сцены не выбран."
                this.tgLog msg; this.setStatus msg kind:#err
                messageBox msg title:"Рендеры в Telegram"
                return false
            )
            local saved = false
            try(saved = saveMaxFile targetFile quiet:true)catch(saved = false)
            if not saved do (
                tgPhase = #complete
                local msg = "Ошибка сохранения сцены. 3ds Max оставлен открытым."
                this.tgLog msg; this.setStatus msg kind:#err
                messageBox msg title:"Рендеры в Telegram"
                return false
            )
            this.tgLog ("Scene saved: " + targetFile)
        ) else (
            if getSaveRequired() do (
                tgPhase = #complete
                local msg = "В сцене есть несохранённые изменения. Закрытие/выключение отменено."
                this.tgLog msg; this.setStatus msg kind:#err
                messageBox msg title:"Рендеры в Telegram"
                return false
            )
        )

        if tgSelectedAction == 2 then (
            this.tgLog "Closing 3ds Max after Batch Render."
            this.setStatus "Закрываю 3ds Max..." kind:#ok
            tgPhase = #closing
            quitMax #noPrompt
            true
        ) else if tgSelectedAction == 3 then (
            this.tgLog "Scheduling Windows shutdown in 900 seconds."
            this.setStatus "ПК выключится через 15 минут (отмена: Стоп или shutdown /a)." kind:#ok
            tgPhase = #shutdown
            local res = DOSCommand "shutdown.exe /s /t 900 /c \"CreativeLaunch CAMERA BATCH: выключение ПК через 15 минут после рендера\""
            if res == 0 then quitMax #noPrompt
            else (
                tgPhase = #complete
                local msg = "Не удалось запланировать выключение Windows. 3ds Max оставлен открытым."
                this.tgLog msg; this.setStatus msg kind:#err
                messageBox msg title:"Рендеры в Telegram"
            )
            true
        ) else true
    ),

    fn tgOpenChatOnly = (
        if tgPhase == #rendering or tgPhase == #stabilizing or tgPhase == #sending do (
            messageBox "Дождитесь завершения текущей операции или нажмите «Стоп»." title:"Рендеры в Telegram"
            return()
        )
        if not (this.tgValidateChat showMsg:true) do return()
        this.tgDeleteFile ((this.tgGetDataRoot()) + "\\status.txt")
        if this.tgLaunchHelper "OpenChat" do (
            tgPhase = #opening
            this.setStatus ("Ищу чат «" + tgTargetChat + "» в Telegram Desktop...") kind:#idle
            this.tgSetTimerActive true
        )
    ),

    fn tgSendTest = (
        if tgPhase == #rendering or tgPhase == #stabilizing or tgPhase == #sending do (
            messageBox "Дождитесь завершения текущей операции или нажмите «Стоп»." title:"Рендеры в Telegram"
            return()
        )
        if not (this.tgValidateChat showMsg:true) do return()
        if queryBox ("Открыть чат «" + tgTargetChat + "» в Telegram Desktop и отправить тестовое сообщение?") title:"Тест Telegram Desktop" do (
            this.tgDeleteFile ((this.tgGetDataRoot()) + "\\status.txt")
            if this.tgLaunchHelper "Test" do (
                tgPhase = #testing
                this.setStatus ("Отправляю тестовое сообщение в «" + tgTargetChat + "»...") kind:#idle
                this.tgSetTimerActive true
            )
        )
    ),

    fn tgStartBatchWorkflow = (
        if tgPhase == #rendering or tgPhase == #stabilizing or tgPhase == #sending or tgPhase == #testing or tgPhase == #opening do (
            messageBox "Операция уже выполняется! Дождитесь завершения или нажмите «Стоп»." title:"Рендеры в Telegram"
            return()
        )
        if tgSendEnabled and not (this.tgValidateChat showMsg:true) do return()
        this.tgSavePrefs()
        this.tgDeleteFile ((this.tgGetDataRoot()) + "\\status.txt")
        tgExpectedFiles = this.tgGetOutputPaths()
        tgOriginalExpectedFiles = for p in tgExpectedFiles collect p
        if tgExpectedFiles.count == 0 do (
            messageBox "В Batch Render нет включённых видов с указанным Output Filename (.jpg, .png, .tif, .exr, .cxr)!\nУкажите папку сохранения выше и нажмите «Применить ко всем»." title:"Рендеры в Telegram"
            return()
        )

        local confirmTxt = "Запустить очередь Batch Render?\n\nАктивных видов для рендера: " + (tgExpectedFiles.count as string)
        if tgSendEnabled then
            confirmTxt += "\nЧат Telegram: " + tgTargetChat + "\nПосле завершения файлы будут отправлены в Telegram Desktop."
        else
            confirmTxt += "\nОтправка в Telegram отключена."
        confirmTxt += "\nДействие после: " + tgActionLabels[tgSelectedAction] + "\n\nПродолжить?"

        if queryBox confirmTxt title:"Рендеры в Telegram" do (
            this.tgCaptureBaselines()
            this.tgSaveExpectedList()
            tgLastMonitorDetails = ""
            tgBatchStartDate = (dotNetClass "System.DateTime").Now
            tgPhase = #rendering
            this.tgLog ("Starting Batch Render (" + (tgExpectedFiles.count as string) + " views). Telegram: " + (tgSendEnabled as string))
            this.setStatus "Запущен Batch Render..." kind:#idle
            this.tgSetTimerActive false

            try (
                batchRenderMgr.Render()
                local endedAt = (dotNetClass "System.DateTime").Now
                local dur = endedAt.Subtract tgBatchStartDate
                tgBatchDurationSeconds = dur.TotalSeconds as integer
                tgMonitorStartedAt = endedAt
                tgPhase = #stabilizing
                this.setStatus "Batch Render завершён. Проверяю запись файлов на диск..." kind:#idle
                this.tgSetTimerActive true
            ) catch (
                tgPhase = #error
                local err = "Ошибка запуска Batch Render: " + (getCurrentException() as string)
                this.tgLog err; this.setStatus err kind:#err
                messageBox err title:"Рендеры в Telegram"
            )
        )
    ),

    fn tgSendExistingWorkflow = (
        if tgPhase == #rendering or tgPhase == #stabilizing or tgPhase == #sending do (
            messageBox "Сейчас уже выполняется операция. Дождитесь завершения или нажмите «Стоп»." title:"Рендеры в Telegram"
            return()
        )
        if not (this.tgValidateChat showMsg:true) do return()
        local savedOutputs = this.tgLoadExpectedList()
        if savedOutputs.count == 0 do (
            savedOutputs = this.tgGetOutputPaths()
        )
        if savedOutputs.count == 0 do (
            messageBox "Нет списка файлов для отправки. Убедитесь, что в Batch Render прописаны пути вывода." title:"Рендеры в Telegram"
            return()
        )
        local disc = this.tgResolveExpectedFiles savedOutputs
        local resolved = disc[1]; local missing = disc[2]; local dirs = disc[3]
        if missing.count > 0 then (
            local rep = this.tgFormatDiscoveryReport missing dirs
            this.setStatus "Не все файлы рендеров найдены на диске." kind:#err
            this.tgLog rep
            messageBox rep title:"Рендеры в Telegram — автопоиск"
        ) else (
            tgExpectedFiles = resolved
            this.tgSaveExpectedList()
            tgBatchDurationSeconds = 0
            if this.tgStartSending() do this.tgSetTimerActive true
        )
    ),

    fn tgCancelWorkflow = (
        try(DOSCommand "shutdown.exe /a")catch()
        if tgPhase == #sending or tgPhase == #testing or tgPhase == #opening then (
            tgSelectedAction = 1
            this.tgUpdateUI()
            this.setStatus "Автозакрытие/выключение отменено (текущая операция в Telegram завершится)." kind:#idle
        ) else (
            this.tgSetTimerActive false
            tgPhase = #cancelled
            this.setStatus "Мониторинг и пост-действия остановлены." kind:#idle
        )
    ),

    fn tgOnPollTick = (
        local statP = (this.tgGetDataRoot()) + "\\status.txt"
        if tgPhase == #opening or tgPhase == #testing or tgPhase == #sending then (
            local st = trimRight (trimLeft (this.tgReadText statP))
            if st != "" do (
                if (matchPattern st pattern:"SUCCESS*") then (
                    this.tgSetTimerActive false
                    if tgPhase == #opening then (
                        tgPhase = #idle
                        this.setStatus st kind:#ok
                        messageBox (st + "\n\nПроверьте открывшийся чат в Telegram Desktop.") title:"Рендеры в Telegram"
                    ) else if tgPhase == #testing then (
                        tgPhase = #idle
                        this.setStatus st kind:#ok
                        messageBox (st + "\n\nПроверьте, что тестовое сообщение пришло в нужный чат.") title:"Рендеры в Telegram"
                    ) else if tgPhase == #sending then (
                        this.setStatus st kind:#ok
                        this.tgRunPostAction()
                    )
                ) else if (matchPattern st pattern:"ERROR*") then (
                    this.tgSetTimerActive false
                    tgPhase = #error
                    this.setStatus st kind:#err
                    messageBox st title:"Рендеры в Telegram — ошибка"
                ) else if (matchPattern st pattern:"PROGRESS*") then (
                    this.setStatus st kind:#idle
                )
            )
        ) else if tgPhase == #stabilizing then (
            local allStable = true
            local readyCount = 0
            local waitingDetails = ""
            local now = (dotNetClass "System.DateTime").Now
            local elapsed = (now.Subtract tgMonitorStartedAt).TotalSeconds

            local srcPaths = if tgOriginalExpectedFiles.count > 0 then tgOriginalExpectedFiles else tgExpectedFiles
            local disc = this.tgResolveExpectedFiles srcPaths newerThan:tgBatchStartDate
            local resolvedPaths = disc[1]; local missingPaths = disc[2]; local searchDirs = disc[3]

            for i = 1 to srcPaths.count do (
                local p = resolvedPaths[i]
                local thisStable = false
                local reason = ""
                if p == "" then reason = "ожидание файла"
                else (
                    try (
                        local fi = dotNetObject "System.IO.FileInfo" p
                        fi.Refresh()
                        local curSz = fi.Length
                        local curTk = fi.LastWriteTimeUtc.Ticks
                        if curSz <= 0 then reason = "пустой файл"
                        else (
                            if curSz == tgPreviousSizes[i] and curTk == tgPreviousTicks[i] then tgStableCounts[i] += 1
                            else tgStableCounts[i] = 0
                            tgPreviousSizes[i] = curSz
                            tgPreviousTicks[i] = curTk
                            thisStable = (tgStableCounts[i] >= 3)
                            if not thisStable do reason = "запись " + (tgStableCounts[i] as string) + "/3"
                        )
                    ) catch (reason = "чтение...")
                )
                if thisStable then readyCount += 1
                else (
                    allStable = false
                    local disp = if p != "" then p else srcPaths[i]
                    local det = (getFilenameFile disp) + " (" + reason + ")"
                    if waitingDetails == "" then waitingDetails = det else waitingDetails += "; " + det
                )
            )

            if missingPaths.count > 0 do allStable = false
            if allStable then (
                tgBatchDurationSeconds = ((now.Subtract tgBatchStartDate).TotalSeconds) as integer
                tgExpectedFiles = resolvedPaths
                this.tgSaveExpectedList()
                this.tgSetTimerActive false
                if tgSendEnabled then (
                    this.setStatus ("Файлы готовы (" + (resolvedPaths.count as string) + " шт.). Запускаю Telegram Desktop...") kind:#ok
                    if this.tgStartSending() do this.tgSetTimerActive true
                ) else (
                    tgPhase = #complete
                    this.tgRunPostAction()
                )
            ) else (
                local detTxt = "Проверка файлов: " + ((srcPaths.count - missingPaths.count) as string) + "/" + (srcPaths.count as string) + " (" + (readyCount as string) + " гот.) " + waitingDetails
                if detTxt != tgLastMonitorDetails do (tgLastMonitorDetails = detTxt; this.tgLog detTxt)
                this.setStatus detTxt kind:#idle
                if elapsed > tgMonitorTimeoutSeconds do (
                    this.tgSetTimerActive false
                    tgPhase = #error
                    local errTxt = "Тайм-аут ожидания файлов (" + (tgMonitorTimeoutSeconds as string) + " сек.)."
                    this.setStatus errTxt kind:#err
                    messageBox (errTxt + "\n\n" + (this.tgFormatDiscoveryReport missingPaths searchDirs)) title:"Рендеры в Telegram"
                )
            )
        )
    ),

    fn buildWin rootCtl = (
        this.tgLoadPrefs()
        uiRoot = mkPanel rootCtl cBg
        uiPlace uiRoot 0 0 600 710
        uiTabs = #(); uiTabBtns = #(); uiAllInputs = #()

        -- Шапка
        local ic = dotNetObject "System.Windows.Forms.PictureBox"
        uiPlace ic 12 10 34 34
        ic.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
        local iconPath = (getFilenamePath (if scriptSourcePath != "" then scriptSourcePath else getSourceFileName())) + "icon.png"
        if doesFileExist iconPath do (
            try (
                local bytes = (dotNetClass "System.IO.File").ReadAllBytes iconPath
                local ms = dotNetObject "System.IO.MemoryStream" bytes
                local img = (dotNetClass "System.Drawing.Image").FromStream ms
                local bmp = dotNetObject "System.Drawing.Bitmap" img
                try(dotNet.setLifetimeControl bmp #dotnet)catch()
                ic.Image = bmp; img.Dispose(); ms.Dispose()
            )catch()
        )
        uiRoot.Controls.Add ic; uiRound ic 8

        local lbTtl = mkLbl uiRoot "CAMERA BATCH" 12.0 cText bold:true
        uiPlace lbTtl 54 8 320 22
        local lbSub = mkLbl uiRoot "камеры комнат · Tech-генератор · Batch Render · Export · v3.7" 8.5 cSub
        uiPlace lbSub 54 28 480 16

        local btnHelp = mkBtn uiRoot "?" cCard cText "help" bold:true fsz:10.0
        uiPlace btnHelp 560 12 28 28; uiRound btnHelp 0

        local sep = mkPanel uiRoot cLine
        uiPlace sep 12 50 576 1

        -- 4 Вкладки
        local tNames = #("1. Комнаты", "2. Генератор Tech", "3. Пресеты и Batch", "4. Export")
        for i = 1 to 4 do (
            local tb = mkLbl uiRoot tNames[i] 8.5 (if i == activeTab then cAccentText else cText) bold:true align:#center
            tb.BackColor = uiDC (if i == activeTab then cAccent else cCard)
            tb.Cursor = uiHand(); tb.Tag = (i as string)
            uiPlace tb (12 + (i - 1) * 145) 56 141 26
            uiRound tb 8
            dotNet.addEventHandler tb "Click" CBH_onTab
            dotNet.setLifetimeControl tb #dotnet
            append uiTabBtns tb

            local tp = mkPanel uiRoot cBg
            uiPlace tp 0 88 600 588
            tp.Visible = (i == activeTab)
            append uiTabs tp
        )

        -- ==================== ВКЛАДКА 1: КОМНАТЫ И КАМЕРЫ ====================
        local t1 = uiTabs[1]
        local cRooms = mkPanel t1 cPanel
        uiPlace cRooms 12 4 576 286; uiRound cRooms 10
        local lRTitle = mkLbl cRooms "Комнаты (галочка управляет Batch Render)" 9.0 cSub
        uiPlace lRTitle 12 6 350 18
        uiPlace (mkLbl cRooms "Вкл" 8.0 cSub align:#center) 8 26 26 16
        uiPlace (mkLbl cRooms "№" 8.0 cSub align:#center) 34 26 34 16
        uiPlace (mkLbl cRooms "Название" 8.0 cSub) 72 26 126 16
        uiPlace (mkLbl cRooms "Тип" 8.0 cSub align:#center) 202 26 48 16
        uiPlace (mkLbl cRooms "Ш" 8.0 cSub align:#center) 254 26 44 16
        uiPlace (mkLbl cRooms "⇄" 8.0 cSub align:#center) 300 26 20 16
        uiPlace (mkLbl cRooms "В" 8.0 cSub align:#center) 322 26 44 16

        uiRoomPanel = mkPanel cRooms cPanel
        uiPlace uiRoomPanel 10 44 558 198
        uiRoomPanel.AutoScroll = true
        syncRoomCheckboxesFromBatch()
        rebuildRoomRows()

        local bAddR = mkBtn cRooms "+ Комната" cCard cText "add_row" bold:true fsz:8.5
        uiPlace bAddR 12 248 96 28; uiRound bAddR 7
        local bDelR = mkBtn cRooms "- Удалить" cCard cText "del_row" fsz:8.5
        uiPlace bDelR 114 248 86 28; uiRound bDelR 7
        local bEnAll = mkBtn cRooms "Вкл все" cCard cText "en_all" fsz:8.5
        uiPlace bEnAll 206 248 76 28; uiRound bEnAll 7
        local bDisAll = mkBtn cRooms "Выкл все" cCard cText "dis_all" fsz:8.5
        uiPlace bDisAll 288 248 76 28; uiRound bDisAll 7
        local bApplyR = mkBtn cRooms "Обновить изменения" cAccent cAccentText "apply_rows" bold:true fsz:8.5
        uiPlace bApplyR 372 248 192 28; uiRound bApplyR 8

        local cCams = mkPanel t1 cPanel
        uiPlace cCams 12 298 576 284; uiRound cCams 10
        local lCTitle = mkLbl cCams "Список назначенных камер (двойной клик — в вид)" 9.0 cSub
        uiPlace lCTitle 12 6 400 18

        uiCamList = dotNetObject "System.Windows.Forms.ListBox"
        uiCamList.BackColor = uiDC cInput; uiCamList.ForeColor = uiDC cText
        uiCamList.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
        uiCamList.Font = uiFont 8.5
        uiPlace uiCamList 12 28 552 172
        cCams.Controls.Add uiCamList
        dotNet.addEventHandler uiCamList "SelectedIndexChanged" CBH_onCamSel
        dotNet.addEventHandler uiCamList "DoubleClick" CBH_onCamDbl
        dotNet.setLifetimeControl uiCamList #dotnet

        local lEN = mkLbl cCams "Имя:" 8.5 cSub; uiPlace lEN 12 208 32 22
        uiEditName = mkInp cCams "" "cam_name" 46 208 214 22
        local lEW = mkLbl cCams "Ш:" 8.5 cSub; uiPlace lEW 266 208 20 22
        uiEditW = mkInp cCams "1800" "cam_w" 288 208 56 22 align:#right
        local bESw = mkBtn cCams "⇄" cCard cText "cam_swap" fsz:8.5
        uiPlace bESw 348 208 24 22; uiRound bESw 5
        local lEH = mkLbl cCams "В:" 8.5 cSub; uiPlace lEH 376 208 20 22
        uiEditH = mkInp cCams "1350" "cam_h" 398 208 56 22 align:#right
        local lEF = mkLbl cCams "Кадр:" 8.5 cSub; uiPlace lEF 462 208 38 22
        uiEditFrame = mkInp cCams "0" "cam_frame" 502 208 62 22 align:#right

        local bCSave = mkBtn cCams "Сохранить" cAccent cAccentText "cam_save" bold:true fsz:8.5
        uiPlace bCSave 12 240 100 30; uiRound bCSave 8
        local bCJump = mkBtn cCams "В камеру (Вид)" cCard cText "cam_jump" fsz:8.5
        uiPlace bCJump 118 240 112 30; uiRound bCJump 8
        local bCRep = mkBtn cCams "Заменить на выдел." cCard cText "cam_replace" fsz:8.5
        uiPlace bCRep 236 240 124 30; uiRound bCRep 8
        local bCTog = mkBtn cCams "Вкл/Выкл" cCard cText "cam_toggle" fsz:8.5
        uiPlace bCTog 366 240 94 30; uiRound bCTog 8
        local bCDel = mkBtn cCams "Удалить" cCard cErr "cam_remove" fsz:8.5
        uiPlace bCDel 466 240 98 30; uiRound bCDel 8

        -- ==================== ВКЛАДКА 2: ГЕНЕРАТОР TECH ====================
        local t2 = uiTabs[2]
        local cOpt = mkPanel t2 cPanel
        uiPlace cOpt 12 4 576 74; uiRound cOpt 10
        mkTog cOpt "Авто-DOF (выкл для Tech)" "opt_dof" 12 10 200 24 autoDOF
        local lAF = mkLbl cOpt "Кадр Art:" 8.5 cSub; uiPlace lAF 220 12 58 20
        mkInp cOpt (artFrame as string) "opt_artframe" 282 11 54 22 align:#right
        local bTb = mkBtn cOpt "+ В Toolbar" cCard cText "to_toolbar" fsz:8.5
        uiPlace bTb 454 10 110 24; uiRound bTb 7
        mkTog cOpt "Авто-разрешение вида при заходе в камеру (Safe Frame)" "opt_camres" 12 40 420 24 autoCamRes

        local cGen = mkPanel t2 cPanel
        uiPlace cGen 12 86 576 310; uiRound cGen 10
        local lGT = mkLbl cGen "Авто-генератор Tech-камер по замкнутому сплайну" 9.0 cSub
        uiPlace lGT 12 8 400 18

        local lGR = mkLbl cGen "Комната:" 8.5 cSub; uiPlace lGR 12 34 60 22
        uiTechRoom = mkBtn cGen "Комната ▾" cInput cText "gen_room_cycle" fsz:8.5
        uiPlace uiTechRoom 76 33 176 24; uiRound uiTechRoom 6

        uiPickSpline = mkBtn cGen "Выбрать сплайн комнаты" cCard cText "gen_spline" fsz:8.5
        uiPlace uiPickSpline 260 33 156 24; uiRound uiPickSpline 7
        uiShiftWall = mkBtn cGen "Стартовая стена ⟳" cCard cText "gen_shift" fsz:8.5
        uiPlace uiShiftWall 422 33 142 24; uiRound uiShiftWall 7

        uiWallLbls = #()
        uiWBoxes = #()
        local wCoords = #(#(12, 70), #(296, 70), #(12, 102), #(296, 102))
        local wDefNames = #("Стена 1 (Верх):", "Стена 2 (Прав):", "Стена 3 (Низ):", "Стена 4 (Лев):")
        for w = 1 to 4 do (
            local wx = wCoords[w][1]; local wy = wCoords[w][2]
            local wl = mkLbl cGen wDefNames[w] 8.5 cText
            uiPlace wl wx wy 210 22
            local wb = mkInp cGen (techWallCounts[w] as string) ("gen_w:" + (w as string)) (wx + 214) wy 54 22 align:#center
            append uiWallLbls wl
            append uiWBoxes wb
        )

        local lFoc = mkLbl cGen "Фокус (мм):" 8.5 cSub; uiPlace lFoc 12 140 76 22
        mkInp cGen (techFocalLength as string) "gen_focal" 90 140 54 22 align:#right
        local lCH = mkLbl cGen "Выс. кам:" 8.5 cSub; uiPlace lCH 156 140 62 22
        mkInp cGen (techAxisHeightMm as string) "gen_camh" 220 140 64 22 align:#right
        local lRH = mkLbl cGen "Потолок:" 8.5 cSub; uiPlace lRH 296 140 58 22
        mkInp cGen (techRoomHeightMm as string) "gen_ceilh" 356 140 64 22 align:#right
        local lPad = mkLbl cGen "Отступ %:" 8.5 cSub; uiPlace lPad 432 140 64 22
        mkInp cGen (techFramePadding as string) "gen_pad" 500 140 64 22 align:#right

        local placeNames = #("Авто (Внутри / За стеной + Clip)", "Только внутри комнаты", "Всегда за стеной + Clip")
        local pIdx = if techPlacementMode >= 1 and techPlacementMode <= 3 then techPlacementMode else 1
        local bPlace = mkBtn cGen (placeNames[pIdx] + " ▾") cInput cText "gen_place_cycle" fsz:8.0
        uiPlace bPlace 12 177 236 24; uiRound bPlace 6

        mkTog cGen "Авто-подбор высоты кадра под пропорции стены" "gen_aspect" 260 176 304 26 techAutoWallAspect

        local bGenGo = mkBtn cGen "СОЗДАТЬ / ОБНОВИТЬ TECH-КАМЕРЫ" cAccent cAccentText "gen_go" bold:true fsz:10.0
        uiPlace bGenGo 12 252 552 38; uiRound bGenGo 19

        -- ==================== ВКЛАДКА 3: ПРЕСЕТЫ И BATCH ====================
        local t3 = uiTabs[3]
        local cPre = mkPanel t3 cPanel
        uiPlace cPre 12 4 576 222; uiRound cPre 10
        mkTog cPre "Лимит широкой стороны (при создании):" "opt_maxdim" 12 8 264 24 useMaxDim
        mkInp cPre (maxDim as string) "opt_maxdim_val" 280 9 64 22 align:#right
        mkTog cPre "Авто-пресет к новым" "opt_autopre" 362 8 198 24 autoApplyPreset

        local sepRps1 = mkPanel cPre cLine; uiPlace sepRps1 12 36 552 1
        local lRpsT = mkLbl cPre "Пресеты Render Setup (весь Render Setup + разрешение):" 8.5 cSub
        uiPlace lRpsT 12 40 318 16
        uiRpsInfo = mkLbl cPre "" 8.0 cSub align:#right
        uiPlace uiRpsInfo 332 40 232 16

        local bDefD = mkBtn cPre "Черн. по умолч." cCard cText "rps_save_def_draft" fsz:8.0
        uiPlace bDefD 12 60 126 24; uiRound bDefD 6
        local bDefF = mkBtn cPre "Чист. по умолч." cCard cText "rps_save_def_final" fsz:8.0
        uiPlace bDefF 142 60 126 24; uiRound bDefF 6
        local bScnD = mkBtn cPre "Черн. в проект" cCard cText "rps_save_scn_draft" fsz:8.0
        uiPlace bScnD 274 60 124 24; uiRound bScnD 6
        local bScnF = mkBtn cPre "Чист. в проект" cCard cText "rps_save_scn_final" fsz:8.0
        uiPlace bScnF 402 60 124 24; uiRound bScnF 6
        local bRpsRst = mkBtn cPre "↺" cCard cSub "rps_reset_scn" bold:true fsz:9.5
        uiPlace bRpsRst 532 60 32 24; uiRound bRpsRst 6
        try(
            local ttRps = dotNetObject "System.Windows.Forms.ToolTip"
            ttRps.SetToolTip bDefD "Сохранить текущий Render Setup как ЧЕРНОВОЙ по умолчанию для всех проектов"
            ttRps.SetToolTip bDefF "Сохранить текущий Render Setup как ЧИСТОВОЙ по умолчанию для всех проектов"
            ttRps.SetToolTip bScnD "Сохранить текущий Render Setup как ЧЕРНОВОЙ только для этого проекта"
            ttRps.SetToolTip bScnF "Сохранить текущий Render Setup как ЧИСТОВОЙ только для этого проекта"
            ttRps.SetToolTip bRpsRst "Сбросить локальные настройки проекта к пресетам по умолчанию"
            dotNet.setLifetimeControl ttRps #dotnet
        )catch()

        local sepRps2 = mkPanel cPre cLine; uiPlace sepRps2 12 90 552 1

        local lPConf = mkLbl cPre "Пресеты Tone Mapping:" 8.5 cSub; uiPlace lPConf 12 98 148 22
        uiConfPath = mkInp cPre presetConfPath "conf_path" 164 98 318 22
        local bBrConf = mkBtn cPre "Обзор..." cCard cText "conf_browse" fsz:8.5
        uiPlace bBrConf 488 98 76 22; uiRound bBrConf 6

        local bConfSel = mkBtn cPre "К выбранной" cCard cText "conf_sel" fsz:8.5
        uiPlace bConfSel 12 130 130 28; uiRound bConfSel 7
        local bConfRm = mkBtn cPre "К комнате" cCard cText "conf_room" fsz:8.5
        uiPlace bConfRm 148 130 130 28; uiRound bConfRm 7
        local bConfAll = mkBtn cPre "Ко ВСЕМ (своя копия)" cAccent cAccentText "conf_all" bold:true fsz:8.5
        uiPlace bConfAll 284 130 154 28; uiRound bConfAll 7
        local bConfRst = mkBtn cPre "Сбросить" cCard cText "conf_reset" fsz:8.5
        uiPlace bConfRst 444 130 120 28; uiRound bConfRst 7

        local bBake = mkBtn cPre "Запечь VFB → в камеру" cCard cText "vfb_bake" fsz:8.5
        uiPlace bBake 12 166 180 28; uiRound bBake 7
        local bLoadV = mkBtn cPre "Из камеры → в VFB" cCard cText "vfb_load" fsz:8.5
        uiPlace bLoadV 198 166 180 28; uiRound bLoadV 7
        local bSaveC = mkBtn cPre "Сохранить VFB → .conf" cCard cText "vfb_save" fsz:8.5
        uiPlace bSaveC 384 166 180 28; uiRound bSaveC 7

        local lRpsNote = mkLbl cPre "При переключении Черновой ↔ Чистовой правки Render Setup автоматически сохраняются в проект" 7.5 cSub
        uiPlace lRpsNote 12 198 552 18

        local cSc = mkPanel t3 cPanel
        uiPlace cSc 12 232 576 88; uiRound cSc 10
        local lScT = mkLbl cSc "Масштабирование разрешения (для чистовых рендеров)" 9.0 cSub
        uiPlace lScT 12 5 400 18
        local bS05 = mkBtn cSc "0.5x" cCard cText "sc:0.5" fsz:8.5; uiPlace bS05 12 26 58 24; uiRound bS05 6
        local bS075 = mkBtn cSc "0.75x" cCard cText "sc:0.75" fsz:8.5; uiPlace bS075 74 26 58 24; uiRound bS075 6
        local bS10 = mkBtn cSc "1.0x (База)" cCard cText "sc:1.0" fsz:8.5; uiPlace bS10 136 26 84 24; uiRound bS10 6
        local bS15 = mkBtn cSc "1.5x" cCard cText "sc:1.5" fsz:8.5; uiPlace bS15 224 26 58 24; uiRound bS15 6
        local bS20 = mkBtn cSc "2.0x" cCard cText "sc:2.0" fsz:8.5; uiPlace bS20 286 26 58 24; uiRound bS20 6
        local lScC = mkLbl cSc "Свой:" 8.5 cSub; uiPlace lScC 356 26 38 22
        mkInp cSc (resMultiplier as string) "sc_custom_val" 396 26 60 22 align:#right
        local bScGo = mkBtn cSc "Применить" cCard cText "sc_custom" fsz:8.5; uiPlace bScGo 462 26 102 24; uiRound bScGo 6

        local bScAll = mkBtn cSc "Масштаб ко ВСЕМ" cCard cText "sc_all" fsz:8.5; uiPlace bScAll 12 55 180 26; uiRound bScAll 7
        local bScRm = mkBtn cSc "К активной комнате" cCard cText "sc_room" fsz:8.5; uiPlace bScRm 198 55 180 26; uiRound bScRm 7
        local bScSel = mkBtn cSc "К выбранной камере" cCard cText "sc_sel" fsz:8.5; uiPlace bScSel 384 55 180 26; uiRound bScSel 7

        local cOut = mkPanel t3 cPanel
        uiPlace cOut 12 326 576 88; uiRound cOut 10
        local lOutT = mkLbl cOut "Папка сохранения рендеров (Batch Render)" 9.0 cSub
        uiPlace lOutT 12 5 400 18
        uiOutDir = mkInp cOut outDir "out_dir" 12 26 470 22
        local bBrOut = mkBtn cOut "Папка..." cCard cText "out_browse" fsz:8.5; uiPlace bBrOut 488 26 76 22; uiRound bBrOut 6

        local lFmt = mkLbl cOut "Формат:" 8.5 cSub; uiPlace lFmt 12 55 54 22
        local bExt = mkBtn cOut (extList[extIdx] + " ▾") cInput cText "out_ext_cycle" fsz:8.5
        uiPlace bExt 70 54 76 24; uiRound bExt 6
        mkTog cOut "Добавлять '_' перед кадром" "out_under" 156 54 254 24 addUnderscore
        local bOutApply = mkBtn cOut "Применить ко всем" cAccent cAccentText "out_apply_all" bold:true fsz:8.5
        uiPlace bOutApply 420 54 144 24; uiRound bOutApply 6

        local cBat = mkPanel t3 cPanel
        uiPlace cBat 12 420 576 126; uiRound cBat 10
        local bSync = mkBtn cBat "Синхронизировать ВСЕ камеры сцены в Batch Render" cCard cText "batch_sync" fsz:9.0
        uiPlace bSync 12 8 552 28; uiRound bSync 8
        local bSort = mkBtn cBat "ОТСОРТИРОВАТЬ И ВЫРОВНЯТЬ НУМЕРАЦИЮ (1..N)" cAccent cAccentText "batch_sort" bold:true fsz:9.5
        uiPlace bSort 12 42 552 36; uiRound bSort 18

        local bOpenB = mkBtn cBat "Открыть / Обновить Batch Render" cCard cText "batch_open" fsz:8.5
        uiPlace bOpenB 12 86 264 30; uiRound bOpenB 8
        uiBtnDraft = mkBtn cBat "Черновой" cCard cText "mode_draft" bold:true fsz:9.0
        uiPlace uiBtnDraft 284 86 136 30; uiRound uiBtnDraft 8
        uiBtnFinal = mkBtn cBat "Чистовой" cCard cText "mode_final" bold:true fsz:9.0
        uiPlace uiBtnFinal 426 86 138 30; uiRound uiBtnFinal 8

        -- ==================== ВКЛАДКА 4: EXPORT / РЕНДЕРЫ В TELEGRAM ====================
        local t4 = uiTabs[4]
        local cTg = mkPanel t4 cPanel
        uiPlace cTg 12 4 576 264; uiRound cTg 10
        local lTgT = mkLbl cTg "Рендеры в Telegram" 9.5 cText bold:true
        uiPlace lTgT 12 10 220 20

        local lTgC = mkLbl cTg "Чат:" 8.5 cSub; uiPlace lTgC 12 44 34 22
        uiTgChat = mkInp cTg tgTargetChat "tg_chat" 48 44 280 22
        local bTgFind = mkBtn cTg "Найти чат" cCard cText "tg_open_chat" fsz:8.5
        uiPlace bTgFind 334 43 90 24; uiRound bTgFind 6
        local bTgTest = mkBtn cTg "Тест" cCard cText "tg_test" fsz:8.5
        uiPlace bTgTest 428 43 60 24; uiRound bTgTest 6
        local bTgApp = mkBtn cTg "TG ↗" cCard cText "tg_launch_app" fsz:8.5
        uiPlace bTgApp 492 43 72 24; uiRound bTgApp 6

        local lTgP = mkLbl cTg "Код-пароль:" 8.5 cSub; uiPlace lTgP 12 78 74 22
        uiTgPass = mkInp cTg tgPasscode "tg_pass" 88 78 240 22
        uiTgPass.UseSystemPasswordChar = true
        local bTgClrP = mkBtn cTg "Очистить" cCard cText "tg_clear_pass" fsz:8.5
        uiPlace bTgClrP 334 77 90 24; uiRound bTgClrP 6
        local lTgPH = mkLbl cTg "если TG заблокирован" 7.5 cSub; uiPlace lTgPH 428 81 136 18

        local lTgM = mkLbl cTg "Формат:" 8.5 cSub; uiPlace lTgM 12 113 54 22
        local mIdx = if tgSendMode >= 1 and tgSendMode <= 2 then tgSendMode else 1
        uiBtnTgSendMode = mkBtn cTg (tgSendModeLabels[mIdx] + " ▾") cInput cText "tg_mode_cycle" fsz:8.0
        uiPlace uiBtnTgSendMode 68 112 188 24; uiRound uiBtnTgSendMode 6
        mkTog cTg "По комнатам (N_Имя)" "tg_group_by_room" 268 112 220 24 tgGroupByRoom

        local lTgA = mkLbl cTg "После:" 8.5 cSub; uiPlace lTgA 12 147 46 22
        local aIdx = if tgSelectedAction >= 1 and tgSelectedAction <= 3 then tgSelectedAction else 1
        uiBtnTgAction = mkBtn cTg (tgActionLabels[aIdx] + " ▾") cInput cText "tg_action_cycle" fsz:8.0
        uiPlace uiBtnTgAction 60 146 196 24; uiRound uiBtnTgAction 6
        mkTog cTg "Сохранить сцену перед выходом" "tg_save_scene" 268 146 296 24 tgSaveBeforeClose

        mkTog cTg "Отправлять в Telegram" "tg_enabled" 12 180 210 24 tgSendEnabled

        local startLbl = if tgSendEnabled then "ЗАПУСТИТЬ BATCH → В TELEGRAM" else "ЗАПУСТИТЬ BATCH (БЕЗ TELEGRAM)"
        uiBtnTgStart = mkBtn cTg startLbl cAccent cAccentText "tg_start_batch" bold:true fsz:9.5
        uiPlace uiBtnTgStart 12 210 326 42; uiRound uiBtnTgStart 21
        uiBtnTgResend = mkBtn cTg "Отправить готовые" cCard cText "tg_send_existing" fsz:8.5
        uiPlace uiBtnTgResend 344 210 142 42; uiRound uiBtnTgResend 8
        uiBtnTgCancel = mkBtn cTg "Стоп" cCard cErr "tg_cancel" bold:true fsz:8.5
        uiPlace uiBtnTgCancel 492 210 72 42; uiRound uiBtnTgCancel 8
        try (
            local ttTg = dotNetObject "System.Windows.Forms.ToolTip"
            ttTg.SetToolTip uiTgChat "Точное название чата или группы в Telegram Desktop (например: Избранное)"
            ttTg.SetToolTip uiTgPass "Локальный код-пароль Telegram Desktop (шифруется через Windows DPAPI только для этого ПК)"
            ttTg.SetToolTip uiBtnTgSendMode "Файлами (без сжатия) или Картинками (сжатый альбом для быстрого просмотра)"
            ttTg.SetToolTip bTgClrP "Удалить сохранённый код-пароль с этого ПК"
            ttTg.SetToolTip bTgFind "Найти и открыть указанный чат в Telegram Desktop без отправки сообщений"
            ttTg.SetToolTip bTgTest "Отправить короткое тестовое сообщение в указанный чат"
            ttTg.SetToolTip bTgApp "Открыть приложение Telegram Desktop"
            ttTg.SetToolTip uiBtnTgResend "Найти и отправить файлы последнего Batch Render без повторного запуска рендера"
            ttTg.SetToolTip uiBtnTgCancel "Остановить ожидание файлов или отменить автозакрытие / выключение ПК"
            dotNet.setLifetimeControl ttTg #dotnet
        )catch()

        local cTgInfo = mkPanel t4 cPanel
        uiPlace cTgInfo 12 276 576 134; uiRound cTgInfo 10
        local lTgIT = mkLbl cTgInfo "Памятка по работе" 9.0 cSub bold:true
        uiPlace lTgIT 12 10 220 18
        local lTgI1 = mkLbl cTgInfo "• Telegram Desktop должен быть запущен на этом ПК." 8.5 cSub
        uiPlace lTgI1 12 34 552 18
        local lTgI2 = mkLbl cTgInfo "• Если включён код-пароль, укажите его выше — он хранится локально в шифрованном виде (DPAPI)." 8.5 cSub
        uiPlace lTgI2 12 56 552 18
        local lTgI3 = mkLbl cTgInfo "• Укажите точное название чата (как в списке диалогов) и проверьте кнопкой «Тест»." 8.5 cSub
        uiPlace lTgI3 12 78 552 18
        local lTgI4 = mkLbl cTgInfo "• Рендеры отправляются файлами без сжатия сразу после окончания Batch Render." 8.5 cSub
        uiPlace lTgI4 12 100 552 18

        -- Нижняя строка состояния
        uiDot = mkPanel uiRoot cSub
        uiPlace uiDot 14 688 8 8; uiRound uiDot 0
        uiStatus = mkLbl uiRoot "Готов к работе." 8.5 cSub
        uiPlace uiStatus 28 682 560 20
        this.updateRenderModeUI()
        this.tgUpdateUI()
    ),

    fn getDefaultRpsDir = (
        local d = (getDir #plugcfg) + "\\CreativeLaunch_Presets"
        try(makeDir d all:true)catch()
        d
    ),

    fn getDefaultRpsPath modeSym = (
        (this.getDefaultRpsDir()) + (if modeSym == #draft then "\\Draft_Default.rps" else "\\Final_Default.rps")
    ),

    fn getSceneRpsAppId modeSym = (if modeSym == #draft then 778860 else 778861),

    fn hasSceneRps modeSym = (
        local s = getAppData rootNode (this.getSceneRpsAppId modeSym)
        (s != undefined and s != "")
    ),

    fn hasDefaultRps modeSym = (doesFileExist (this.getDefaultRpsPath modeSym)),

    fn saveCurrentRenderSetupToFile filePath = (
        try(if renderSceneDialog.isOpen() do renderSceneDialog.commit())catch()
        local ok = false
        try(ok = renderpresets.SaveAll 0 filePath)catch(ok = false)
        ok
    ),

    fn loadRenderSetupFromFile filePath = (
        if not (doesFileExist filePath) do return false
        local wasOpen = false
        try(wasOpen = renderSceneDialog.isOpen())catch()
        if wasOpen do try(renderSceneDialog.close())catch()
        local ok = false
        try(ok = renderpresets.LoadAll 0 filePath)catch(ok = false)
        if wasOpen do (
            try(renderSceneDialog.open())catch()
            try(renderSceneDialog.update())catch()
        )
        ok
    ),

    fn updateRenderModeUI = (
        if uiBtnDraft != undefined do (
            local isD = (activeRenderMode == "draft")
            uiBtnDraft.BackColor = uiDC (if isD then cAccent else cCard)
            uiBtnDraft.ForeColor = uiDC (if isD then cAccentText else cText)
        )
        if uiBtnFinal != undefined do (
            local isF = (activeRenderMode == "final")
            uiBtnFinal.BackColor = uiDC (if isF then cAccent else cCard)
            uiBtnFinal.ForeColor = uiDC (if isF then cAccentText else cText)
        )
        if uiRpsInfo != undefined do (
            local dSt = if (this.hasSceneRps #draft) then "в проекте" else if (this.hasDefaultRps #draft) then "по умолч." else "не задан"
            local fSt = if (this.hasSceneRps #final) then "в проекте" else if (this.hasDefaultRps #final) then "по умолч." else "не задан"
            uiRpsInfo.Text = "Черн: " + dSt + "  ·  Чист: " + fSt
        )
    ),

    fn saveRenderPresetDefault modeSym = (
        local p = this.getDefaultRpsPath modeSym
        local ok = this.saveCurrentRenderSetupToFile p
        local lbl = if modeSym == #draft then "Черновой" else "Чистовой"
        if ok then (
            activeRenderMode = if modeSym == #draft then "draft" else "final"
            try(setAppData rootNode 778862 activeRenderMode)catch()
            this.updateRenderModeUI()
            return (lbl + " Render Setup сохранён ПО УМОЛЧАНИЮ для всех проектов")
        ) else (
            return ("Не удалось сохранить " + lbl + " пресет по умолчанию")
        )
    ),

    fn saveRenderPresetScene modeSym silent:false = (
        local tmp = (getDir #temp) + "\\CL_scene_preset_save.rps"
        local ok = this.saveCurrentRenderSetupToFile tmp
        local lbl = if modeSym == #draft then "Черновой" else "Чистовой"
        if ok and (doesFileExist tmp) then (
            try(
                local bytes = (dotNetClass "System.IO.File").ReadAllBytes tmp
                local b64 = (dotNetClass "System.Convert").ToBase64String bytes
                setAppData rootNode (this.getSceneRpsAppId modeSym) b64
                try(deleteFile tmp)catch()
                if not silent do (
                    activeRenderMode = if modeSym == #draft then "draft" else "final"
                    try(setAppData rootNode 778862 activeRenderMode)catch()
                    this.updateRenderModeUI()
                )
                return (lbl + " Render Setup сохранён локально в текущий проект")
            ) catch (
                try(deleteFile tmp)catch()
                return ("Ошибка записи " + lbl + " пресета в проект")
            )
        ) else (
            return ("Не удалось сохранить " + lbl + " пресет в проект")
        )
    ),

    fn resetSceneRenderPresets = (
        try(setAppData rootNode 778860 "")catch()
        try(setAppData rootNode 778861 "")catch()
        try(setAppData rootNode 778862 "")catch()
        activeRenderMode = ""
        this.updateRenderModeUI()
        return "Локальные настройки проекта сброшены — используются пресеты по умолчанию"
    ),

    fn switchRenderPreset modeSym = (
        local targetStr = if modeSym == #draft then "draft" else "final"
        local lbl = if modeSym == #draft then "Черновой" else "Чистовой"

        -- Автосохранение правок предыдущего режима в память текущего проекта
        if activeRenderMode != "" and activeRenderMode != targetStr do (
            local prevSym = if activeRenderMode == "draft" then #draft else #final
            this.saveRenderPresetScene prevSym silent:true
        )

        local loadedFrom = ""
        local ok = false

        if this.hasSceneRps modeSym then (
            local b64 = getAppData rootNode (this.getSceneRpsAppId modeSym)
            local tmp = (getDir #temp) + "\\CL_scene_preset_load.rps"
            try(
                local bytes = (dotNetClass "System.Convert").FromBase64String b64
                (dotNetClass "System.IO.File").WriteAllBytes tmp bytes
                ok = this.loadRenderSetupFromFile tmp
                try(deleteFile tmp)catch()
                if ok do loadedFrom = "из проекта"
            )catch(ok = false)
        ) else if this.hasDefaultRps modeSym then (
            ok = this.loadRenderSetupFromFile (this.getDefaultRpsPath modeSym)
            if ok do loadedFrom = "по умолчанию"
        ) else (
            return (lbl + " пресет ещё не задан! Настройте Render Setup и нажмите «Сохранить по умолчанию».")
        )

        if ok then (
            activeRenderMode = targetStr
            try(setAppData rootNode 778862 activeRenderMode)catch()
            this.updateRenderModeUI()
            return ("Включён " + lbl + " Render Setup (" + loadedFrom + ") · " + (renderWidth as string) + "x" + (renderHeight as string))
        ) else (
            return ("Не удалось загрузить " + lbl + " Render Setup")
        )
    ),

    fn syncAllSceneCamerasToBatch =
    (
        local renamedCount = 0
        local addedCount = 0
        -- 1. Переименовываем Name и Camera в Batch Render по имени файла из Output Path
        for i = 1 to batchRenderMgr.numViews do
        (
            local v = batchRenderMgr.GetView i
            if v.outputFilename != undefined and v.outputFilename != "" do
            (
                local outName = getFilenameFile v.outputFilename
                if outName != "" do
                (
                    if isValidNode v.camera do
                    (
                        if (stricmp v.camera.name outName != 0) do
                        (
                            local camNode = v.camera
                            freeNameFromUnassignedClones outName ignoreCam:camNode
                            camNode.name = outName
                            try(if isProperty camNode #target and isValidNode camNode.target do camNode.target.name = (outName + ".Target"))catch()
                        )
                    )
                    safeSetBatchViewName v outName
                    renamedCount += 1
                )
            )
        )
        -- 2. Добавляем камеры сцены, которых ещё нет в Batch Render
        for c in cameras where (classOf c != Targetobject) do
        (
            if not (isCameraInBatch c) do
            (
                if (addOrUpdateCameraInBatch c) do addedCount += 1
            )
        )
        saveToScene()
        return (renamedCount + addedCount)
    ),

    fn showUI =
    (
        try
        (
            if rol_CoronaAutoTechMgr != undefined and rol_CoronaAutoTechMgr.isDisplayed do
            (
                dialogPos = GetDialogPos rol_CoronaAutoTechMgr
                destroyDialog rol_CoronaAutoTechMgr
            )
        )catch()

        rollout rol_CoronaAutoTechMgr "CAMERA BATCH v3.7" width:600 height:710
        (
            dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:600 height:710
            timer tmTgPoll "" interval:1500 active:false
            on rol_CoronaAutoTechMgr open do
            (
                g_CoronaAutoTechMgr.buildWin rootCtl
                g_CoronaAutoTechMgr.refreshTechGeneratorUI()
                local initCam = undefined
                if selection.count == 1 and (superClassOf selection[1] == camera) then
                    initCam = selection[1]
                else if selection.count == 1 and (classOf selection[1] == Targetobject) do
                (
                    for c in cameras where (classOf c != Targetobject) and c.target == selection[1] do (initCam = c; exit)
                )
                if not (isValidNode initCam) do initCam = viewport.getCamera()
                g_CoronaAutoTechMgr.refreshPreviewListUI selectCam:initCam
                if findItem #(#opening, #testing, #stabilizing, #sending) g_CoronaAutoTechMgr.tgPhase > 0 do
                    tmTgPoll.active = true
            )
            on tmTgPoll tick do
            (
                if g_CoronaAutoTechMgr != undefined do g_CoronaAutoTechMgr.tgOnPollTick()
            )
            on rol_CoronaAutoTechMgr close do
            (
                enableAccelerators = true
                tmTgPoll.active = false
                try(g_CoronaAutoTechMgr.dialogPos = GetDialogPos rol_CoronaAutoTechMgr)catch()
            )
        )

        if dialogPos != unsupplied then
            createDialog rol_CoronaAutoTechMgr pos:dialogPos style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox)
        else
            createDialog rol_CoronaAutoTechMgr style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox)
    )
)

global CBH_onTab, CBH_onCmd, CBH_onTog, CBH_onInpLost, CBH_onInpKey, CBH_onFocusIn, CBH_onFocusOut
global CBH_onRoomAct, CBH_onRoomCombo, CBH_onCamSel, CBH_onCamDbl, CBH_onGenRoom, CBH_onGenCombo, CBH_onOutCombo

fn CBH_onFocusIn s e = (enableAccelerators = false)
fn CBH_onFocusOut s e = (enableAccelerators = true)
fn CBH_onTab s e = (g_CoronaAutoTechMgr.switchTab ((s.Tag as string) as integer))
fn CBH_onCamSel s e = (
    if not g_CoronaAutoTechMgr.uiBusy do g_CoronaAutoTechMgr.onSelectPreviewCam (s.SelectedIndex + 1)
)
fn CBH_onCamDbl s e = (
    local idx = s.SelectedIndex + 1
    if idx > 0 do (
        local msg = g_CoronaAutoTechMgr.jumpToPreviewCam idx
        if msg != "" do g_CoronaAutoTechMgr.setStatus msg kind:#ok
    )
)
fn CBH_onGenRoom s e = (
    if not g_CoronaAutoTechMgr.uiBusy do (
        g_CoronaAutoTechMgr.activeTechRowIdx = s.SelectedIndex + 1
        g_CoronaAutoTechMgr.refreshTechGeneratorUI()
    )
)
fn CBH_onGenCombo s e = (
    g_CoronaAutoTechMgr.techPlacementMode = s.SelectedIndex + 1
    g_CoronaAutoTechMgr.saveToScene()
)
fn CBH_onOutCombo s e = (
    g_CoronaAutoTechMgr.extIdx = s.SelectedIndex + 1
    g_CoronaAutoTechMgr.saveToScene()
)
fn CBH_onRoomCombo s e = (
    local parts = filterString (s.Tag as string) ":"
    if parts.count == 2 do (
        local idx = parts[2] as integer
        g_CoronaAutoTechMgr.rows[idx].type = s.SelectedIndex + 1
        g_CoronaAutoTechMgr.saveToScene()
    )
)
fn CBH_onRoomAct s e = (
    local parts = filterString (s.Tag as string) ":"
    if parts.count != 2 do return()
    local act = parts[1]; local idx = parts[2] as integer
    local g = g_CoronaAutoTechMgr
    case act of (
        "r_en": (
            local st = not g.rows[idx].enabledInBatch
            local cnt = g.setRoomBatchRenderEnabled idx st
            g.updateRoomCheckboxesUI()
            g.setStatus ("Комната '" + g.rows[idx].name + "' -> Batch Render: " + (if st then "ВКЛ" else "ВЫКЛ") + " (" + (cnt as string) + " кам.)") kind:#ok
        )
        "r_type": (
            g.rows[idx].type = if g.rows[idx].type == 1 then 2 else 1
            s.Text = if g.rows[idx].type == 2 then "art" else "tech"
            g.saveToScene()
        )
        "r_swap": (
            local tmp = g.rows[idx].width; g.rows[idx].width = g.rows[idx].height; g.rows[idx].height = tmp
            g.saveToScene(); g.rebuildRoomRows()
            g.setStatus ("Поменяли Ш/В для строки " + (idx as string)) kind:#ok
        )
        "r_assign": (
            local msg = g.assignCameraToRow idx
            if msg != "" do g.setStatus msg kind:#ok
        )
        "r_auto": (
            local msg = g.generateAutoTechCamerasForRow idx
            if msg != "" do g.setStatus msg kind:#ok
        )
        "r_del": (
            local msg = g.deleteRoomRow idx
            if msg != "" do g.setStatus msg kind:#ok
        )
    )
)
fn CBH_onTog s e = (
    local g = g_CoronaAutoTechMgr
    local tag = s.Tag as string
    local tObj = s.GetType()
    local p = if classOf s == dotNetObject and (tObj.Name == "Panel") then s else s.Parent
    case tag of (
        "opt_dof": (g.autoDOF = not g.autoDOF; g.setTogUI p g.autoDOF; g.saveToScene())
        "opt_camres": (
            g.autoCamRes = not g.autoCamRes; g.setTogUI p g.autoCamRes; g.saveToScene()
            if g.autoCamRes and (viewport.getCamera() != undefined) do g.syncViewportToCameraResolution (viewport.getCamera()) fromRedraw:false
        )
        "gen_aspect": (g.techAutoWallAspect = not g.techAutoWallAspect; g.setTogUI p g.techAutoWallAspect; g.saveToScene())
        "opt_maxdim": (g.useMaxDim = not g.useMaxDim; g.setTogUI p g.useMaxDim; g.saveToScene())
        "opt_autopre": (g.autoApplyPreset = not g.autoApplyPreset; g.setTogUI p g.autoApplyPreset; g.saveToScene())
        "out_under": (g.addUnderscore = not g.addUnderscore; g.setTogUI p g.addUnderscore; g.saveToScene())
        "tg_enabled": (g.tgSendEnabled = not g.tgSendEnabled; g.setTogUI p g.tgSendEnabled; g.tgUpdateUI(); g.tgSavePrefs())
        "tg_group_by_room": (g.tgGroupByRoom = not g.tgGroupByRoom; g.setTogUI p g.tgGroupByRoom; g.tgSavePrefs())
        "tg_save_scene": (g.tgSaveBeforeClose = not g.tgSaveBeforeClose; g.setTogUI p g.tgSaveBeforeClose; g.tgSavePrefs())
    )
)
fn CBH_onInpKey s e = (
    enableAccelerators = false
    if e.KeyValue == 13 do (
        e.SuppressKeyPress = true
        CBH_onInpLost s e
    )
)
fn CBH_onInpLost s e = (
    if e != undefined do enableAccelerators = true
    local g = g_CoronaAutoTechMgr
    local tag = s.Tag as string
    local parts = filterString tag ":"
    if parts.count == 2 then (
        local act = parts[1]; local idx = parts[2] as integer
        case act of (
            "r_num": (g.rows[idx].num = s.Text; g.saveToScene(); g.refreshTechGeneratorUI())
            "r_name": (g.rows[idx].name = s.Text; g.saveToScene(); g.refreshTechGeneratorUI())
            "r_w": (local v = s.Text as integer; if v != undefined and v >= 64 do (g.rows[idx].width = v; g.saveToScene()))
            "r_h": (local v = s.Text as integer; if v != undefined and v >= 64 do (g.rows[idx].height = v; g.saveToScene()))
            "gen_w": (
                local v = s.Text as integer
                if v != undefined and v >= 0 do (
                    g.techWallCounts[idx] = v
                    case idx of (1: g.rows[g.activeTechRowIdx].w1Count = v; 2: g.rows[g.activeTechRowIdx].w2Count = v; 3: g.rows[g.activeTechRowIdx].w3Count = v; 4: g.rows[g.activeTechRowIdx].w4Count = v)
                    g.saveToScene()
                )
            )
        )
    ) else (
        case tag of (
            "opt_artframe": (local v = s.Text as integer; if v != undefined and v >= 0 do (g.artFrame = v; g.saveToScene()))
            "gen_focal": (local v = (substituteString s.Text "," ".") as float; if v != undefined and v >= 10 do (g.techFocalLength = v; g.saveToScene()))
            "gen_camh": (local v = (substituteString s.Text "," ".") as float; if v != undefined and v >= 100 do (g.techAxisHeightMm = v; g.saveToScene()))
            "gen_ceilh": (local v = (substituteString s.Text "," ".") as float; if v != undefined and v >= 500 do (g.techRoomHeightMm = v; g.saveToScene()))
            "gen_pad": (local v = (substituteString s.Text "," ".") as float; if v != undefined and v >= 0 do (g.techFramePadding = v; g.saveToScene()))
            "opt_maxdim_val": (local v = s.Text as integer; if v != undefined and v >= 500 do (g.maxDim = v; g.saveToScene()))
            "conf_path": (g.presetConfPath = s.Text; g.saveToScene())
            "out_dir": (g.outDir = s.Text; g.saveToScene())
            "sc_custom_val": (local v = (substituteString s.Text "," ".") as float; if v != undefined and v >= 0.1 do (g.resMultiplier = v; g.saveToScene()))
            "tg_chat": (g.tgTargetChat = trimRight (trimLeft s.Text); g.tgSavePrefs())
            "tg_pass": (g.tgSavePasscode s.Text)
        )
    )
)
fn CBH_onCmd s e = (
    local g = g_CoronaAutoTechMgr
    for tb in g.uiAllInputs do (try(CBH_onInpLost tb undefined)catch())
    for rc in g.uiRoomCtrls do (
        try(CBH_onInpLost rc[2] undefined; CBH_onInpLost rc[3] undefined; CBH_onInpLost rc[5] undefined; CBH_onInpLost rc[6] undefined)catch()
    )
    local tag = s.Tag as string
    local parts = filterString tag ":"
    if parts.count == 2 then (
        if parts[1] == "sc" then (
            local mult = parts[2] as float
            g.setStatus (g.scaleResolutionsByMultiplier mult targetScope:#all) kind:#ok
            return()
        ) else (
            CBH_onRoomAct s e
            return()
        )
    )
    if g.uiConfPath != undefined do g.presetConfPath = g.uiConfPath.Text
    if g.uiOutDir != undefined do g.outDir = g.uiOutDir.Text
    if g.uiTgChat != undefined do g.tgTargetChat = trimRight (trimLeft g.uiTgChat.Text)
    case tag of (
        "help": (
            messageBox (
                "CAMERA BATCH v3.7 (CreativeLaunch)\n\n" +
                "1. Комнаты:\n" +
                "   • Галочка «Вкл» управляет рендером комнаты в Batch Render.\n" +
                "   • «Присвоить» — привязать выделенную камеру; «AutoTech» — создать Tech-камеры по сплайну.\n" +
                "   • «✕» — удалить комнату (с запросом удаления её камер).\n\n" +
                "2. Генератор Tech:\n" +
                "   • Выберите замкнутый сплайн (Rectangle / Line), задайте камеры по стенам и нажмите «Создать».\n\n" +
                "3. Пресеты и Batch:\n" +
                "   • «Черновой ↔ Чистовой» — переключение полного Render Setup (.rps) и разрешения. «По умолч.» сохраняет для всех проектов, «В проект» — только в текущую сцену.\n" +
                "   • Пресеты Tone Mapping (.conf), масштаб (0.5x–2.0x), папка вывода и сортировка Batch Render.\n\n" +
                "4. Export:\n" +
                "   • «Рендеры в Telegram» — запуск Batch Render с автоматической отправкой готовых файлов в выбранный чат Telegram Desktop (без сжатия) и авто-закрытием/выключением ПК."
            ) title:"Справка — CAMERA BATCH"
        )
        "add_row": (g.addRoomRow(); g.rebuildRoomRows(); g.refreshTechGeneratorUI(); g.setStatus "Добавлена новая комната" kind:#ok)
        "del_row": (if g.rows.count > 1 then (g.removeLastRoomRow(); g.rebuildRoomRows(); g.refreshTechGeneratorUI(); g.setStatus "Удалена последняя строка" kind:#ok) else g.setStatus "Должна остаться минимум 1 комната" kind:#err)
        "en_all": (g.setAllRoomsBatchRenderEnabled true; g.updateRoomCheckboxesUI(); g.setStatus "Все комнаты включены в Batch Render" kind:#ok)
        "dis_all": (g.setAllRoomsBatchRenderEnabled false; g.updateRoomCheckboxesUI(); g.setStatus "Все комнаты выключены из Batch Render" kind:#ok)
        "apply_rows": (g.setStatus (g.applyRoomChangesToScene()) kind:#ok)
        "cam_swap": (
            local w = g.uiEditW.Text; g.uiEditW.Text = g.uiEditH.Text; g.uiEditH.Text = w
        )
        "cam_save": (
            local idx = g.getSelectedCamIdx()
            local w = g.uiEditW.Text as integer; local h = g.uiEditH.Text as integer; local f = g.uiEditFrame.Text as integer
            if w != undefined and h != undefined and f != undefined do (
                local msg = g.saveEditedPreviewCam idx g.uiEditName.Text w h f
                if msg != "" do g.setStatus msg kind:#ok
            )
        )
        "cam_jump": (local msg = g.jumpToPreviewCam (g.getSelectedCamIdx()); if msg != "" do g.setStatus msg kind:#ok)
        "cam_replace": (local msg = g.replacePreviewCamWithSelection (g.getSelectedCamIdx()); if msg != "" do g.setStatus msg kind:#ok)
        "cam_toggle": (local msg = g.togglePreviewCamInBatch (g.getSelectedCamIdx()); if msg != "" do g.setStatus msg kind:#ok)
        "cam_remove": (local msg = g.removePreviewCamFromList (g.getSelectedCamIdx()); if msg != "" do g.setStatus msg kind:#ok)
        "to_toolbar": (g.installToolbarMacro showMsg:true)
        "gen_spline": (
            local picked = undefined
            if selection.count == 1 and (superClassOf selection[1] == shape) then picked = selection[1]
            else picked = pickObject prompt:"Укажите замкнутый сплайн комнаты (Rectangle / Line)" filter:(fn f obj = (superClassOf obj == shape))
            if isValidNode picked do (
                g.techSplineNode = picked
                g.rows[g.activeTechRowIdx].splineHandle = picked.handle
                g.saveToScene(); g.refreshTechGeneratorUI()
                g.setStatus ("Выбран сплайн: " + picked.name) kind:#ok
            )
        )
        "gen_shift": (
            local r = g.rows[g.activeTechRowIdx]
            r.startWallOffset = mod (r.startWallOffset + 1) 4
            g.techStartOffset = r.startWallOffset
            g.saveToScene(); g.refreshTechGeneratorUI()
            g.setStatus "Стартовая стена сдвинута по часовой стрелке" kind:#ok
        )
        "gen_room_cycle": (
            if g.rows.count > 0 do (
                g.activeTechRowIdx = (mod g.activeTechRowIdx g.rows.count) + 1
                g.refreshTechGeneratorUI()
            )
        )
        "gen_place_cycle": (
            g.techPlacementMode = (mod g.techPlacementMode 3) + 1
            local placeNames = #("Авто (Внутри / За стеной + Clip)", "Только внутри комнаты", "Всегда за стеной + Clip")
            s.Text = placeNames[g.techPlacementMode] + " ▾"
            g.saveToScene()
        )
        "out_ext_cycle": (
            g.extIdx = (mod g.extIdx g.extList.count) + 1
            s.Text = g.extList[g.extIdx] + " ▾"
            g.saveToScene()
        )
        "gen_go": (local msg = g.generateAutoTechCamerasForRow g.activeTechRowIdx; if msg != "" do g.setStatus msg kind:#ok)
        "conf_browse": (
            local f = getOpenFileName caption:"Выберите пресет постобработки Corona (.conf)" types:"Corona Postprocess (*.conf)|*.conf|All (*.*)|*.*"
            if f != undefined do (g.presetConfPath = f; if g.uiConfPath != undefined do g.uiConfPath.Text = f; g.saveToScene(); g.setStatus ("Пресет: " + filenameFromPath f) kind:#ok)
        )
        "conf_sel": (local msg = g.applyPresetToSelectedCamera(); if msg != "" do g.setStatus msg kind:#ok)
        "conf_room": (local msg = g.applyPresetToRoomCameras g.activeTechRowIdx; if msg != "" do g.setStatus msg kind:#ok)
        "conf_all": (local msg = g.applyPresetToAllCameras(); if msg != "" do g.setStatus msg kind:#ok)
        "conf_reset": (local msg = g.resetSelectedCameraPreset(); if msg != "" do g.setStatus msg kind:#ok)
        "vfb_bake": (local msg = g.bakeVfbToneMappingToSelectedCamera(); if msg != "" do g.setStatus msg kind:#ok)
        "vfb_load": (local msg = g.loadCamToneMappingToVfb(); if msg != "" do g.setStatus msg kind:#ok)
        "vfb_save": (local msg = g.saveVfbToPresetConfFile(); if msg != "" do g.setStatus msg kind:#ok)
        "sc_custom": (g.setStatus (g.scaleResolutionsByMultiplier g.resMultiplier targetScope:#all) kind:#ok)
        "sc_all": (g.setStatus (g.scaleResolutionsByMultiplier g.resMultiplier targetScope:#all) kind:#ok)
        "sc_room": (g.setStatus (g.scaleResolutionsByMultiplier g.resMultiplier targetScope:#room) kind:#ok)
        "sc_sel": (g.setStatus (g.scaleResolutionsByMultiplier g.resMultiplier targetScope:#selected) kind:#ok)
        "out_browse": (
            local p = getSavePath caption:"Выберите папку для сохранения рендеров Batch Render"
            if p != undefined do (g.outDir = p; if g.uiOutDir != undefined do g.uiOutDir.Text = p; g.saveToScene(); g.setStatus ("Папка: " + p) kind:#ok)
        )
        "out_apply_all": (
            local outFolder = trimRight g.outDir "\\/"
            if outFolder == "" then g.setStatus "Сначала укажите папку сохранения!" kind:#err
            else (
                makeDir outFolder all:true
                local sep = if g.addUnderscore then "_" else ""
                local ext = g.extList[g.extIdx]
                local cnt = 0
                for i = 1 to batchRenderMgr.numViews do (
                    local v = batchRenderMgr.GetView i
                    local nm = if (isValidNode v.camera) then v.camera.name else v.name
                    if nm != undefined and nm != "" do (
                        try(v.outputFilename = outFolder + "\\" + nm + sep + ext; cnt += 1)catch()
                    )
                )
                g.saveToScene(); g.refreshBatchRenderUI()
                g.setStatus ("Путь сохранения обновлён для " + (cnt as string) + " видов Batch Render") kind:#ok
            )
        )
        "batch_sync": (
            local cnt = g.syncAllSceneCamerasToBatch()
            g.sortBatchRenderQueue(); g.refreshBatchRenderUI(); g.refreshPreviewListUI()
            g.setStatus ("Синхронизировано камер в Batch Render: " + (cnt as string)) kind:#ok
        )
        "batch_sort": (
            if g.sortBatchRenderQueue() then (
                g.refreshPreviewListUI(); g.refreshBatchRenderUI()
                g.setStatus "Очередь Batch Render отсортирована, нумерация выровнена (1..N)!" kind:#ok
            ) else g.setStatus "В Batch Render пока нет камер." kind:#err
        )
        "batch_open": (g.openBatchRenderUI())
        "rps_save_def_draft": (g.setStatus (g.saveRenderPresetDefault #draft) kind:#ok)
        "rps_save_def_final": (g.setStatus (g.saveRenderPresetDefault #final) kind:#ok)
        "rps_save_scn_draft": (g.setStatus (g.saveRenderPresetScene #draft) kind:#ok)
        "rps_save_scn_final": (g.setStatus (g.saveRenderPresetScene #final) kind:#ok)
        "rps_reset_scn": (
            if queryBox "Сбросить локальные настройки Render Setup текущего проекта к пресетам по умолчанию?" title:"Сброс пресетов проекта" do (
                g.setStatus (g.resetSceneRenderPresets()) kind:#ok
            )
        )
        "mode_draft": (g.setStatus (g.switchRenderPreset #draft) kind:#ok)
        "mode_final": (g.setStatus (g.switchRenderPreset #final) kind:#ok)
        "tg_action_cycle": (
            g.tgSelectedAction = (mod g.tgSelectedAction 3) + 1
            g.tgUpdateUI()
            g.tgSavePrefs()
        )
        "tg_mode_cycle": (
            g.tgSendMode = if g.tgSendMode == 1 then 2 else 1
            g.tgUpdateUI()
            g.tgSavePrefs()
        )
        "tg_open_chat": (g.tgOpenChatOnly())
        "tg_test": (g.tgSendTest())
        "tg_clear_pass": (
            if g.uiTgPass != undefined do g.uiTgPass.Text = ""
            g.tgSavePasscode ""
            g.setStatus "Сохранённый код-пароль Telegram удалён с этого ПК." kind:#ok
        )
        "tg_launch_app": (
            if g.tgOpenApp() then g.setStatus "Открываю Telegram Desktop..." kind:#ok
            else g.setStatus "Не удалось запустить Telegram Desktop автоматически." kind:#err
        )
        "tg_start_batch": (g.tgStartBatchWorkflow())
        "tg_send_existing": (g.tgSendExistingWorkflow())
        "tg_cancel": (g.tgCancelWorkflow())
    )
)

fn fn_CoronaAutoTechCamWatch =
(
    if g_CoronaAutoTechMgr == undefined or not g_CoronaAutoTechMgr.autoCamRes do return()
    local curCam = viewport.getCamera()
    if curCam != g_CoronaAutoTechMgr.lastActiveCam do
    (
        g_CoronaAutoTechMgr.lastActiveCam = curCam
        if isValidNode curCam do g_CoronaAutoTechMgr.syncViewportToCameraResolution curCam fromRedraw:true
    )
)

g_CoronaAutoTechMgr = CoronaAutoTechController()
g_CoronaAutoTechMgr.scriptSourcePath = getSourceFileName()
g_CoronaAutoTechMgr.loadFromScene()
g_CoronaAutoTechMgr.showUI()

registerRedrawViewsCallback fn_CoronaAutoTechCamWatch
callbacks.addScript #viewportChange "fn_CoronaAutoTechCamWatch()" id:#CoronaAutoTechCamResSync
if (viewport.getCamera() != undefined) do g_CoronaAutoTechMgr.syncViewportToCameraResolution (viewport.getCamera()) fromRedraw:false
