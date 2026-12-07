/*
================================================================================
  Corona Auto Tech & Batch Manager v1.2 (3ds Max + Chaos Corona 14)
  v1.2: разделы окна сворачиваются кликом по заголовку (ПКМ - оставить открытым только этот раздел)
  v2.4: «Из Batch Render» - комнаты собираются из готовой очереди камер
  v2.3: исправлена ошибка «Unable to convert ... System.Drawing.Font» при переходах по окну
  v2.2: переносимость: логотип и пресет .conf ищутся рядом со скриптом (папка presets), без чужих путей
  v2.1: быстрее: вкладки строятся один раз и пересобираются только при изменении данных
  v2.0: новое окно в стиле CreativeLaunch (вкладки Комнаты / Генератор / Постобработка / Настройки и окно камеры)
  v1.3: запуск из CreativeLaunch (scripts\CAMERA_BATCH): логотип - icon.png рядом со скриптом,
        кнопка на панель больше не ставится сама при каждом запуске (только по «+ В Toolbar»)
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
global CB_UI, CB_dlg
global CB_onClick, CB_onDbl, CB_applyField, CB_onFieldKey, CB_onFieldLeave, CB_onFocusIn, CB_onFocusOut, CB_shapeFilter
try (destroyDialog CB_dlg) catch ()
/* ---------- удержание .NET-объектов окна ----------
   Шрифты и картинки, отданные элементам окна, держим в глобальных переменных.
   Пока на них есть ссылка, сборщик мусора MAXScript их не уничтожит
   (иначе окно падает с «Parameter is not valid»). Общие для всех скриптов CreativeLaunch. */
global CL_heldList, CL_heldSlots, CL_fontCache
fn CL_hold o slot:"" = (
	if o != undefined do (
		try (dotNet.setLifetimeControl o #dotnet) catch ()
		if slot == "" then (
			if CL_heldList == undefined do CL_heldList = #()
			append CL_heldList o
		)
		else (
			if CL_heldSlots == undefined do CL_heldSlots = Dictionary #string
			PutDictValue CL_heldSlots slot o
		)
	)
	o
)
fn CL_slotOf ctl = ("ctl" + ((ctl.GetHashCode()) as string))
fn CL_font s bold:false = (
	if CL_fontCache == undefined do CL_fontCache = Dictionary #string
	local k = (s as string) + (if bold then "b" else "r")
	local f = if (HasDictValue CL_fontCache k) then (GetDictValue CL_fontCache k) else undefined
	if f != undefined do (try (f.GetHeight()) catch (f = undefined))
	if f == undefined do (
		local fs = dotNetClass "System.Drawing.FontStyle"
		f = if bold then (dotNetObject "System.Drawing.Font" "Segoe UI" (s as float) fs.Bold) else (dotNetObject "System.Drawing.Font" "Segoe UI" (s as float))
		-- без #dotnet: шрифт в кэше ничьим окном может не использоваться, и .NET его бы собрал
		PutDictValue CL_fontCache k f
	)
	f
)
-- текст в картинку через GDI (TextRenderer), как его рисуют обычные надписи окна.
-- GDI+ (Graphics.DrawString / MeasureString) в 3ds Max 2026 падает с «Parameter is not valid»
fn CL_text g txt fnt x y w h clr align:#left = (
	local F = dotNetClass "System.Windows.Forms.TextFormatFlags"
	local fl = case align of (
		#center: dotNet.combineEnums F.HorizontalCenter F.VerticalCenter F.SingleLine F.NoPrefix F.NoPadding
		#top: dotNet.combineEnums F.Left F.Top F.SingleLine F.NoPrefix F.NoPadding
		default: dotNet.combineEnums F.Left F.VerticalCenter F.SingleLine F.NoPrefix F.EndEllipsis F.NoPadding
	)
	local r = dotNetObject "System.Drawing.Rectangle" (x as integer) (y as integer) (w as integer) (h as integer)
	(dotNetClass "System.Windows.Forms.TextRenderer").DrawText g txt fnt r clr fl
)
fn CL_textSize txt fnt = (
	local F = dotNetClass "System.Windows.Forms.TextFormatFlags"
	(dotNetClass "System.Windows.Forms.TextRenderer").MeasureText txt fnt (dotNetObject "System.Drawing.Size" 2000 200) (dotNet.combineEnums F.SingleLine F.NoPrefix F.NoPadding)
)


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

    -- Свёрнутые разделы окна (1..7), хранятся в настройках Max, а не в сцене
    -- выбранная камера (номер в camListNodes), 0 - нет
    selIdx = 0,

    -- Фирменный Логотип №1
    logoPath = "",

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
            try
            (
                if CB_UI != undefined and CB_UI.ready do
                    CB_UI.setStatus ("Вид [" + cam.name + "] -> разрешение: " + (targetW as string) + " x " + (targetH as string))
            )catch()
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
            actionMan.executeAction -43434444 "4096"
            actionMan.executeAction -43434444 "4096"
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

    fn refreshPreviewListUI selectCam:undefined =
    (
        buildCameraPreviewList()
        if selectCam != undefined then selIdx = findItem camListNodes selectCam
        else if selIdx > camListNodes.count do selIdx = 0
        if CB_UI != undefined do CB_UI.onData()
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
            "        local p0 = \"" + (substituteString scriptSourcePath "\\" "\\\\") + "\"\n" +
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
    -- ПРЕСЕТЫ ПОСТОБРАБОТКИ CORONA (.CONF) И УПРАВЛЕНИЕ TONE MAPPING
    -- =========================================================================
    fn applyPostprocessConfToCamera cam confPath =
    (
        if not (isValidNode cam) do return false
        if not (doesFileExist confPath) do return false
        if (execute "CoronaRenderer.CoronaFp.loadPostSettings") == undefined do return false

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

        try(setAppData cam 778840 confPath)catch()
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
            messageBox ("Файл пресета не найден:\n" + presetConfPath) title:"Ошибка"
            return ""
        )
        local sIdx = selIdx
        if sIdx < 1 or sIdx > camListNodes.count do
        (
            messageBox "Выберите камеру в списке!" title:"Внимание"
            return ""
        )
        local c = camListNodes[sIdx]
        if this.applyPostprocessConfToCamera c presetConfPath then
            ("Пресет применён к камере [" + c.name + "]")
        else
            "Не удалось применить пресет к выбранной камере."
    ),

    fn applyPresetToRoomCameras rowIdx =
    (
        if not (doesFileExist presetConfPath) do
        (
            messageBox ("Файл пресета не найден:\n" + presetConfPath) title:"Ошибка"
            return ""
        )
        if rowIdx < 1 or rowIdx > rows.count do return ""
        local baseRoom = makePrefix rows[rowIdx].num rows[rowIdx].name
        if baseRoom == "" do return ""

        local count = 0
        for c in cameras where classOf c != Targetobject do
        (
            local parsed = this.parseCameraName c.name
            if (stricmp parsed[5] baseRoom == 0) or (matchPattern c.name pattern:(baseRoom + "_*") ignoreCase:true) do
            (
                if this.applyPostprocessConfToCamera c presetConfPath do count += 1
            )
        )
        return ("Пресет применён к камерам комнаты [" + baseRoom + "]: " + (count as string) + " шт.")
    ),

    fn applyPresetToAllCameras =
    (
        if not (doesFileExist presetConfPath) do
        (
            messageBox ("Файл пресета не найден:\n" + presetConfPath) title:"Ошибка"
            return ""
        )
        local count = 0
        for c in cameras where (classOf c != Targetobject) and (isProperty c #colorMappingPipeline) and (isProperty c #colorMappingOverride) do
        (
            if this.applyPostprocessConfToCamera c presetConfPath do count += 1
        )
        return ("Пресет применён ко ВСЕМ камерам сцены (" + (count as string) + " шт.)")
    ),

    fn resetSelectedCameraPreset =
    (
        local sIdx = selIdx
        if sIdx < 1 or sIdx > camListNodes.count do return ""
        local c = camListNodes[sIdx]
        this.resetCameraPostprocess c
        return ("Пресет сброшен для камеры: " + c.name + " (использует глобальные настройки)")
    ),

    fn bakeVfbToneMappingToSelectedCamera =
    (
        local targetCam = undefined
        if true do
        (
            local sIdx = selIdx
            if sIdx > 0 and sIdx <= camListNodes.count do targetCam = camListNodes[sIdx]
        )
        if not (isValidNode targetCam) do targetCam = viewport.getCamera()
        if not (isValidNode targetCam) do
        (
            messageBox "Выберите камеру в списке или перейдите в вид из камеры!" title:"Внимание"
            return ""
        )

        local globalPipeline = try(renderers.current.colormap_pipeline)catch(undefined)
        if globalPipeline == undefined do
        (
            messageBox "Пайплайн Tone Mapping в VFB пуст или ещё не инициализирован." title:"Внимание"
            return ""
        )

        if isProperty targetCam #colorMappingPipeline do targetCam.colorMappingPipeline = globalPipeline
        if isProperty targetCam #colorMappingOverride do targetCam.colorMappingOverride = true

        return ("Tone Mapping из VFB успешно запечён в камеру: " + targetCam.name)
    ),

    fn loadCamToneMappingToVfb =
    (
        local targetCam = undefined
        if true do
        (
            local sIdx = selIdx
            if sIdx > 0 and sIdx <= camListNodes.count do targetCam = camListNodes[sIdx]
        )
        if not (isValidNode targetCam) do targetCam = viewport.getCamera()
        if not (isValidNode targetCam) do
        (
            messageBox "Выберите камеру в списке или перейдите в вид из камеры!" title:"Внимание"
            return ""
        )

        local camPipeline = try(targetCam.colorMappingPipeline)catch(undefined)
        if camPipeline == undefined do
        (
            messageBox ("У камеры " + targetCam.name + " нет своего стэка Tone Mapping (использует глобальный VFB).") title:"Информация"
            return ""
        )

        try(renderers.current.colormap_pipeline = camPipeline)catch()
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

        local selCam = if true then
        (
            local sIdx = selIdx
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
        this.refreshBatchRenderUI()
        this.refreshPreviewListUI()
    ),

    fn toggleSelectedCamBatchEnabled =
    (
        local sIdx = selIdx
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
        if rows.count == 0 do return()
        if activeTechRowIdx < 1 or activeTechRowIdx > rows.count do activeTechRowIdx = 1
        local curRow = rows[activeTechRowIdx]
        techStartOffset = curRow.startWallOffset
        techWallCounts = #(curRow.w1Count, curRow.w2Count, curRow.w3Count, curRow.w4Count)
        techSplineNode = undefined
        if curRow.splineHandle != 0 do
        (
            local foundNode = maxOps.getNodeByHandle curRow.splineHandle
            if isValidNode foundNode do techSplineNode = foundNode
        )
        if not (isValidNode techSplineNode and analyzeTechRoomSpline()) do
        (
            techRoomPoints = #()
            techWallOrder = #()
        )
        if CB_UI != undefined do CB_UI.onTech()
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
        if idx >= 1 and idx <= camListNodes.count do selIdx = idx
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

    -- окно: CB_UI (CAMERA BATCH в стиле CreativeLaunch), см. ниже
    fn showUI =
    (
        if CB_UI != undefined do CB_UI.open()
    )
)

/* =====================================================================================
   ОКНО CAMERA BATCH в стиле CreativeLaunch
   Вкладки: Комнаты (группы камер), Генератор, Постобработка, Настройки + окно камеры.
   Вся логика (Corona, Batch Render, генератор) - в CoronaAutoTechController выше,
   окно только показывает данные и вызывает его функции.
   Все клики идут через один обработчик: у кнопки в Tag записано «действие|аргумент».
   ===================================================================================== */

-- фильтр выбора сплайна комнаты
fn CB_shapeFilter o = (superClassOf o == shape)

struct CBUI
(
	g = undefined,
	version = "2.4",
	tab = 1,                  -- 1 Комнаты, 2 Генератор, 3 Постобработка, 4 Настройки
	editing = 0,              -- камера в окне правки (номер в g.camListNodes), 0 - нет
	openRooms = #(),          -- какие комнаты развёрнуты
	postScope = 2,            -- пресет: 1 камере, 2 комнате, 3 всем
	scaleScope = 1,           -- масштаб: 1 всем, 2 комнате, 3 камере
	scaleMult = 1.0,
	sortOnOpen = false,
	edName = "", edW = 1800, edH = 1350, edFrame = 0,
	lastStatus = "Готов к работе",
	lastKind = #idle,
	ready = false,
	busy = false,
	dirty = false,
	root = undefined, head = undefined, outRow = undefined, tabBar = undefined, content = undefined, foot = undefined,
	tabs = #(), stDot = undefined, lbStatus = undefined, planBox = undefined,
	edHalf = #(),
	-- быстродействие: у каждого вида своя лента карточек (1-4 вкладки, 5 окно камеры),
	-- она строится один раз и пересобирается только когда изменились данные
	flows = #(undefined, undefined, undefined, undefined, undefined),
	flow = undefined,
	viewNow = 0,
	dirtyView = #(true, true, true, true, true),
	held = #(#(), #(), #(), #(), #(), #()),   -- скругления по видам (6 - шапка, вкладки, подвал)
	heldNow = #(),
	fonts = undefined,
	camInfo = #(),            -- по камерам: #(в рендере, ширина, высота, кадр, комната)
	rowPanels = #(),          -- строки камер на вкладке «Комнаты» (для подсветки без пересборки)
	tabBtns = #(), tabPanel = undefined,
	footKey = 0, headKey = -1,
	techStale = false,             -- поля Ш, ⇄, В в окне камеры: делят строку пополам при любой ширине

	-- цвета CreativeLaunch
	cBg = color 36 31 27, cPanel = color 44 38 33, cCard = color 54 46 40, cHover = color 68 57 48,
	cSel = color 88 64 44, cInput = color 28 24 21, cText = color 238 228 214, cSub = color 168 152 136,
	cAccent = color 224 138 74, cAccentText = color 30 22 16, cLine = color 74 63 54,
	cOk = color 130 196 112, cErr = color 226 92 80, cArtBg = color 59 53 80, cArtText = color 207 196 242,
	wallCols = #((color 255 95 95), (color 90 185 255), (color 120 225 120), (color 255 195 75)),

	/* ---------- примитивы ---------- */

	fn dc c a:255 = ((dotNetClass "System.Drawing.Color").FromArgb a (c.r as integer) (c.g as integer) (c.b as integer)),
	fn pt x y = (dotNetObject "System.Drawing.Point" (x as integer) (y as integer)),
	fn sz w h = (dotNetObject "System.Drawing.Size" (w as integer) (h as integer)),
	fn place ctl x y w h = (
		ctl.Location = pt x y
		ctl.Size = sz (amax 1 w) (amax 1 h)
	),
	fn hand = ((dotNetClass "System.Windows.Forms.Cursors").Hand),
	fn glyph code = (bit.intAsChar code),
	fn iconFont s = (
		local key = "mdl" + (s as string)
		if fonts == undefined do fonts = Dictionary #string
		if HasDictValue fonts key then GetDictValue fonts key
		else (
			local f = dotNetObject "System.Drawing.Font" "Segoe MDL2 Assets" (s as float)
			PutDictValue fonts key f
			f
		)
	),
	fn anc left right top bottom = (
		local A = dotNetClass "System.Windows.Forms.AnchorStyles"
		local r = A.None
		if top do r = dotNet.combineEnums r A.Top
		if bottom do r = dotNet.combineEnums r A.Bottom
		if left do r = dotNet.combineEnums r A.Left
		if right do r = dotNet.combineEnums r A.Right
		r
	),

	-- скругление (r = 0 - круг)
	fn roundIt ctl r = (
		local w = ctl.Width
		local h = ctl.Height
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
		local rg = dotNetObject "System.Drawing.Region" gp
		try (dotNet.setLifetimeControl rg #dotnet) catch ()
		append heldNow rg
		ctl.Region = rg
		gp.Dispose()
	),

	fn mkPanel parent bc = (
		local p = dotNetObject "System.Windows.Forms.Panel"
		p.BackColor = dc bc
		if parent != undefined do parent.Controls.Add p
		dotNet.setLifetimeControl p #dotnet
		p
	),

	-- шрифты окна: свой кэш, без повторных проверок
	fn fnt s bold:false = (
		if fonts == undefined do fonts = Dictionary #string
		local key = (s as string) + (if bold then "b" else "r")
		if HasDictValue fonts key then GetDictValue fonts key
		else (
			local f = CL_font s bold:bold
			PutDictValue fonts key f
			f
		)
	),

	fn mkLabel parent txt fsz fore bold:false align:#left = (
		local l = dotNetObject "System.Windows.Forms.Label"
		l.UseCompatibleTextRendering = false
		l.AutoSize = false
		l.AutoEllipsis = true
		l.Text = txt
		l.Font = fnt fsz bold:bold
		l.ForeColor = dc fore
		l.BackColor = (dotNetClass "System.Drawing.Color").Transparent
		local CA = dotNetClass "System.Drawing.ContentAlignment"
		l.TextAlign = if align == #center then CA.MiddleCenter else if align == #right then CA.MiddleRight else if align == #top then CA.TopLeft else CA.MiddleLeft
		if parent != undefined do parent.Controls.Add l
		dotNet.setLifetimeControl l #dotnet
		l
	),

	-- кнопка: надпись с действием в Tag
	fn mkBtn parent txt actTag bc fore bold:false fsz:9.5 = (
		local b = mkLabel parent txt fsz fore bold:bold align:#center
		b.BackColor = dc bc
		b.Cursor = hand()
		b.Tag = actTag
		b.AutoEllipsis = false
		dotNet.addEventHandler b "Click" CB_onClick
		b
	),

	-- кнопка-значок (шрифт Segoe MDL2 Assets)
	fn mkIcon parent code actTag bc fore fsz:10 = (
		local b = mkBtn parent (glyph code) actTag bc fore
		b.Font = iconFont fsz
		b
	),

	-- поле ввода: тёмная плашка + TextBox; изменение уходит в setField по Tag
	fn mkField parent txt key x y w h align:#right = (
		local bx = mkPanel parent cInput
		place bx x y w h
		roundIt bx 8
		local tb = dotNetObject "System.Windows.Forms.TextBox"
		tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
		local HA = dotNetClass "System.Windows.Forms.HorizontalAlignment"
		tb.TextAlign = if align == #left then HA.Left else if align == #center then HA.Center else HA.Right
		tb.Font = fnt 10 bold:true
		tb.BackColor = dc cInput
		tb.ForeColor = dc cText
		tb.Text = txt
		tb.Tag = key
		place tb 8 ((h - 18) / 2) (w - 16) 18
		tb.Anchor = anc true true true false
		bx.Controls.Add tb
		dotNet.addEventHandler tb "KeyDown" CB_onFieldKey
		dotNet.addEventHandler tb "Leave" CB_onFieldLeave
		dotNet.addEventHandler tb "GotFocus" CB_onFocusIn
		dotNet.addEventHandler tb "LostFocus" CB_onFocusOut
		dotNet.setLifetimeControl tb #dotnet
		bx
	),

	-- переключатель вкл/выкл
	fn mkToggle parent state actTag x y = (
		local t = mkPanel parent (if state then cAccent else cLine)
		place t x y 40 24
		roundIt t 12
		t.Cursor = hand()
		t.Tag = actTag
		local k = mkPanel t (if state then cAccentText else cSub)
		place k (if state then 19 else 3) 3 18 18
		roundIt k 0
		k.Cursor = hand()
		k.Tag = actTag
		dotNet.addEventHandler t "Click" CB_onClick
		dotNet.addEventHandler k "Click" CB_onClick
		t
	),

	-- группа вариантов: подписи, выбранный номер, действие «act|k»
	fn mkSeg parent names cur actTag x y bw h:30 = (
		local s = mkPanel parent cCard
		place s x y (names.count * bw + 6) (h + 6)
		roundIt s ((h + 6) / 2)
		for k = 1 to names.count do (
			local sel = (k == cur)
			local b = mkBtn s names[k] (actTag + "|" + (k as string)) (if sel then cAccent else cCard) (if sel then cAccentText else cSub) bold:sel fsz:9
			place b (3 + (k - 1) * bw) 3 (bw - 2) h
			roundIt b (h / 2)
		)
		s
	),

	-- счётчик «− N +»
	fn mkStepper parent val actTag x y = (
		local s = mkPanel parent cInput
		place s x y 92 30
		roundIt s 9
		local m = mkBtn s "−" (actTag + "|-1") cInput cSub fsz:11
		place m 0 0 28 30
		local v = mkLabel s (val as string) 10 cText bold:true align:#center
		place v 28 0 36 30
		local p = mkBtn s "+" (actTag + "|1") cInput cSub fsz:11
		place p 64 0 28 30
		s
	),

	-- карточка раздела (ширина подгоняется в resizeCards)
	fn mkCard h bc:undefined = (
		local c = mkPanel flow (if bc == undefined then cPanel else bc)
		c.Size = sz 420 h
		c.Margin = dotNetObject "System.Windows.Forms.Padding" 0 0 0 10
		c.Tag = "card"
		c
	),

	fn capt parent txt y = (
		local l = mkLabel parent txt 8.5 cSub bold:true
		place l 14 y 300 18
		l
	),

	-- строка «подпись + пояснение» слева (для переключателей)
	fn optionText parent title sub y = (
		local t = mkLabel parent title 9.5 cText
		place t 14 y 290 20
		t.Anchor = anc true true true false
		if sub != "" do (
			local s = mkLabel parent sub 8 cSub
			place s 14 (y + 19) 290 16
			s.Anchor = anc true true true false
		)
	),

	fn loadImg f = (
		if f == undefined or not (doesFileExist f) do return undefined
		try (
			local bytes = (dotNetClass "System.IO.File").ReadAllBytes f
			local ms = dotNetObject "System.IO.MemoryStream" bytes
			local img = (dotNetClass "System.Drawing.Image").FromStream ms
			local bmp = CL_hold (dotNetObject "System.Drawing.Bitmap" img)
			img.Dispose()
			ms.Dispose()
			bmp
		)
		catch undefined
	),

	/* ---------- данные ---------- */

	fn roomPrefix i = (if i >= 1 and i <= g.rows.count then (g.makePrefix g.rows[i].num g.rows[i].name) else ""),

	fn camInRoom c prefix = (
		if prefix == "" or not (isValidNode c) do return false
		local parsed = g.parseCameraName c.name
		(stricmp parsed[5] prefix == 0) or (matchPattern c.name pattern:(prefix + "_*") ignoreCase:true)
	),

	-- комната камеры (номер строки) или 0
	fn roomOfCam c = (
		local res = 0
		for i = 1 to g.rows.count while res == 0 do (if camInRoom c (roomPrefix i) do res = i)
		res
	),

	-- данные всех камер очереди за один проход (раньше каждая строка заново перебирала Batch Render)
	fn collectCams = (
		camInfo = #()
		local byHandle = Dictionary #integer
		for i = 1 to batchRenderMgr.numViews do (
			local v = batchRenderMgr.GetView i
			if isValidNode v.camera and not (HasDictValue byHandle v.camera.handle) do PutDictValue byHandle v.camera.handle i
		)
		local prefixes = for i = 1 to g.rows.count collect (roomPrefix i)
		for c in g.camListNodes do (
			local info = #(false, renderWidth, renderHeight, 0, 0)
			if isValidNode c do (
				if HasDictValue byHandle c.handle do (
					local v = batchRenderMgr.GetView (GetDictValue byHandle c.handle)
					info[1] = v.enabled
					if v.width != undefined and v.width > 0 do info[2] = v.width
					if v.height != undefined and v.height > 0 do info[3] = v.height
					if v.startFrame != undefined do info[4] = (v.startFrame as integer) / TicksPerFrame
				)
				local parsed = g.parseCameraName c.name
				for i = 1 to prefixes.count while info[5] == 0 do (
					local p = prefixes[i]
					if p != "" and ((stricmp parsed[5] p == 0) or (matchPattern c.name pattern:(p + "_*") ignoreCase:true)) do info[5] = i
				)
			)
			append camInfo info
		)
	),

	fn camEnabled c = (
		local vi = g.findBatchViewForCamera c
		if vi > 0 then ((batchRenderMgr.GetView vi).enabled) else false
	),

	fn camDof c = (
		local res = false
		for p in #(#enableDOF, #dofEnable, #useDof) do (try (if isProperty c p and (getProperty c p) == true do res = true) catch ())
		res
	),

	fn fmtRes c = (
		local res = g.getResolutionForCamera c
		if res == undefined then "?" else ((res[1] as string) + " × " + (res[2] as string))
	),

	fn setStatus txt kind:#ok = (
		lastStatus = txt
		lastKind = kind
		if lbStatus != undefined do (
			try (
				lbStatus.Text = txt
				stDot.BackColor = dc (if kind == #ok then cOk else if kind == #err then cErr else cSub)
			)
			catch ()
		)
	),

	fn say msg = (if msg != undefined and msg != "" do setStatus (msg as string)),

	fn loadPrefs = (
		local ini = (getDir #plugcfg) + "\\CreativeLaunch_CAMERA_BATCH.ini"
		sortOnOpen = (getINISetting ini "UI" "sortOnOpen") == "1"
		local t = (getINISetting ini "UI" "tab") as integer
		if t != undefined and t >= 1 and t <= 4 do tab = t
	),
	fn savePrefs = (
		local ini = (getDir #plugcfg) + "\\CreativeLaunch_CAMERA_BATCH.ini"
		setINISetting ini "UI" "sortOnOpen" (if sortOnOpen then "1" else "0")
		setINISetting ini "UI" "tab" (tab as string)
	),

	/* ---------- шапка, вкладки, подвал ---------- */

	fn buildHeader = (
		heldNow = held[6]
		for i = head.Controls.Count - 1 to 0 by -1 do (local c = head.Controls.Item[i]; head.Controls.RemoveAt i; try (c.Dispose()) catch ())
		local w = head.Width
		if editing > 0 and editing <= g.camListNodes.count then (
			local c = g.camListNodes[editing]
			local back = mkIcon head 0xE72B "ed.back" cCard cText fsz:11
			place back 14 12 34 34
			roundIt back 0
			local ri = if editing <= camInfo.count then camInfo[editing][5] else 0
			local isTech = ((findString (toLower c.name) "_tech") != undefined)
			local sub = mkLabel head ((if ri > 0 then ("Комната " + (roomPrefix ri)) else "Без комнаты") + "  ·  " + (if isTech then "TECH" else "ART")) 8.5 cSub
			place sub 58 9 (w - 58 - 120) 18
			sub.Anchor = anc true true true false
			local tl = mkLabel head c.name 12.5 cText bold:true
			place tl 57 27 (w - 57 - 120) 24
			tl.Anchor = anc true true true false
			local en = if editing <= camInfo.count then camInfo[editing][1] else false
			local pill = mkLabel head (if en then "в рендере" else "выключена") 8.5 (if en then cOk else cSub) bold:true align:#center
			pill.BackColor = dc cCard
			place pill (w - 106) 17 92 24
			roundIt pill 12
			pill.Anchor = anc false true true false
		)
		else (
			local logo = dotNetObject "System.Windows.Forms.PictureBox"
			place logo 14 10 38 38
			logo.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
			local li = loadImg ((getFilenamePath g.scriptSourcePath) + "icon.png")
			if li != undefined do logo.Image = li
			head.Controls.Add logo
			local t1 = mkLabel head "CAMERA BATCH" 13 cText bold:true
			place t1 60 8 260 24
			local t2 = mkLabel head ("камеры и Batch Render  ·  v" + version) 8.5 cSub
			place t2 61 32 260 18
			local bs = mkIcon head 0xE895 "sync" cCard cText fsz:11
			place bs (w - 88) 12 34 34
			roundIt bs 0
			bs.Anchor = anc false true true false
			local bh = mkBtn head "?" "help" cCard cText bold:true fsz:11
			place bh (w - 48) 12 34 34
			roundIt bh 0
			bh.Anchor = anc false true true false
		)
	),

	fn buildOutRow = (
		heldNow = held[6]
		for i = outRow.Controls.Count - 1 to 0 by -1 do (local c = outRow.Controls.Item[i]; outRow.Controls.RemoveAt i; try (c.Dispose()) catch ())
		local w = outRow.Width
		local fb = mkPanel outRow cInput
		place fb 12 10 (w - 12 - 12 - 216) 36
		roundIt fb 10
		fb.Anchor = anc true true true false
		fb.Cursor = hand()
		fb.Tag = "outdir"
		dotNet.addEventHandler fb "Click" CB_onClick
		local ic = mkLabel fb (glyph 0xE8B7) 10 cSub align:#center
		ic.Font = iconFont 10
		place ic 6 0 24 36
		ic.Tag = "outdir"
		ic.Cursor = hand()
		dotNet.addEventHandler ic "Click" CB_onClick
		local p = g.outDir
		local shown = if p == "" then "Папка рендеров (по умолчанию - папка сцены)" else (
			local parts = filterString p "\\"
			if parts.count >= 2 then (parts[parts.count - 1] + "\\" + parts[parts.count]) else p
		)
		local tx = mkLabel fb shown 9 cText
		place tx 30 0 (fb.Width - 36) 36
		tx.Anchor = anc true true true false
		tx.Tag = "outdir"
		tx.Cursor = hand()
		dotNet.addEventHandler tx "Click" CB_onClick
		local sg = mkSeg outRow #("JPG", "PNG", "TIF", "EXR", "CXR") g.extIdx "fmt" (w - 12 - 206) 10 40 h:30
		sg.Anchor = anc false true true false
	),

	fn buildTabs = (
		tabPanel = mkPanel tabBar cPanel
		local names = #("Комнаты", "Генератор", "Постобработка", "Настройки")
		tabBtns = #()
		for k = 1 to 4 do append tabBtns (mkBtn tabPanel names[k] ("tab|" + (k as string)) cPanel cSub fsz:9)
	),

	fn paintTabs = (
		for k = 1 to tabBtns.count do (
			local sel = (k == tab)
			local b = tabBtns[k]
			b.BackColor = dc (if sel then cHover else cPanel)
			b.ForeColor = dc (if sel then cText else cSub)
			b.Font = fnt 9 bold:sel
		)
	),

	fn layoutTabs = (
		if tabPanel == undefined do return undefined
		heldNow = held[6]
		local w = tabBar.Width
		place tabPanel 12 8 (w - 24) 40
		roundIt tabPanel 20
		local tw = (tabPanel.Width - 8) / 4.0
		for k = 1 to tabBtns.count do (
			place tabBtns[k] (4 + (k - 1) * tw) 4 (tw - 4) 32
			roundIt tabBtns[k] 16
		)
		-- старые скругления вкладок больше не нужны
		if held[6].count > 60 do held[6] = #()
	),

	-- подвал: точка, статус и кнопки справа. btns - #(#(подпись, действие, главная?), ...)
	fn buildFooter btns = (
		heldNow = held[6]
		for i = foot.Controls.Count - 1 to 0 by -1 do (local c = foot.Controls.Item[i]; foot.Controls.RemoveAt i; try (c.Dispose()) catch ())
		local w = foot.Width
		local bar = mkPanel foot cPanel
		place bar 12 6 (w - 24) 52
		roundIt bar 18
		bar.Anchor = anc true true true false
		local x = bar.Width - 8
		for k = btns.count to 1 by -1 do (
			local bd = btns[k]
			local bw = if bd[1].count > 12 then 150 else (if bd[1].count > 8 then 112 else 96)
			x -= bw
			local danger = (bd[3] == #danger)
			local b = mkBtn bar bd[1] bd[2] (if bd[3] == true then cAccent else if danger then cPanel else cHover) (if bd[3] == true then cAccentText else if danger then cErr else cText) bold:true fsz:9.5
			place b x 8 bw 36
			roundIt b 18
			b.Anchor = anc false true true false
			x -= 6
		)
		stDot = mkPanel bar cSub
		place stDot 14 22 8 8
		roundIt stDot 0
		lbStatus = mkLabel bar lastStatus 8.5 cSub
		place lbStatus 28 8 (x - 30) 36
		lbStatus.Anchor = anc true true true false
		setStatus lastStatus kind:lastKind
	),

	/* ---------- вкладка «Комнаты» ---------- */

	fn camRow parent idx y = (
		local c = g.camListNodes[idx]
		local info = camInfo[idx]
		local en = info[1]
		local sel = (idx == g.selIdx)
		local r = mkPanel parent (if sel then cSel else cCard)
		place r 8 y 404 46
		roundIt r 10
		r.Anchor = anc true true true false
		r.Tag = "cam.sel|" + (idx as string)
		r.Cursor = hand()
		dotNet.addEventHandler r "Click" CB_onClick
		dotNet.addEventHandler r "DoubleClick" CB_onDbl
		rowPanels[idx] = r
		local ck = mkIcon r 0xE73E ("cam.on|" + (idx as string)) (if en then cAccent else cLine) (if en then cAccentText else cLine) fsz:8
		place ck 10 14 18 18
		local nm = mkLabel r c.name 9.5 (if en then cText else cSub) bold:true
		place nm 36 5 250 20
		nm.Anchor = anc true true true false
		local mt = mkLabel r ((info[2] as string) + " × " + (info[3] as string) + "   ·   кадр " + (info[4] as string)) 8 cSub
		place mt 36 24 250 16
		mt.Anchor = anc true true true false
		for l in #(nm, mt) do (
			l.Tag = r.Tag
			l.Cursor = hand()
			dotNet.addEventHandler l "Click" CB_onClick
			dotNet.addEventHandler l "DoubleClick" CB_onDbl
		)
		local acts = #(#(0xE714, "cam.jump"), #(0xE713, "cam.edit"), #(0xE74D, "cam.remove"))
		for k = 1 to acts.count do (
			local b = mkIcon r acts[k][1] (acts[k][2] + "|" + (idx as string)) cHover cText fsz:9
			place b (404 - 6 - (acts.count - k + 1) * 31) 9 28 28
			b.Anchor = anc false true true false
		)
		r
	),

	-- подсветка выбранной камеры без пересборки
	fn paintRow idx sel = (
		if idx >= 1 and idx <= rowPanels.count and rowPanels[idx] != undefined do (
			try (rowPanels[idx].BackColor = dc (if sel then cSel else cCard)) catch ()
		)
	),

	fn roomCard i camIdx = (
		local r = g.rows[i]
		local isOpen = (i <= openRooms.count and openRooms[i])
		local prefix = roomPrefix i
		local h = 54
		if isOpen do h += 8 + 40 + 40 + camIdx.count * 50 + 42
		local c = mkCard h
		c.Name = "room" + (i as string)
		-- заголовок
		local roomOn = r.enabledInBatch
		local ck = mkIcon c 0xE73E ("room.on|" + (i as string)) (if roomOn then cAccent else cLine) (if roomOn then cAccentText else cLine) fsz:9
		place ck 12 15 24 24
		local hd = mkPanel c cPanel
		place hd 44 0 (420 - 44) 54
		hd.Anchor = anc true true true false
		hd.Tag = "room.open|" + (i as string)
		hd.Cursor = hand()
		dotNet.addEventHandler hd "Click" CB_onClick
		local nb = mkLabel hd (if r.num == "" then "?" else r.num) 9 (color 240 178 92) bold:true align:#center
		nb.BackColor = dc cHover
		place nb 0 15 26 24
		roundIt nb 7
		local nmTxt = if r.name == "" then "Новая комната" else r.name
		local nm = mkLabel hd nmTxt 10 cText bold:true
		place nm 34 8 (hd.Width - 34 - 90) 20
		nm.Anchor = anc true true true false
		local meta = (camIdx.count as string) + " камер  ·  " + (r.width as string) + " × " + (r.height as string) + (if roomOn then "" else "  ·  не в рендере")
		local mt = mkLabel hd meta 8 cSub
		place mt 34 28 (hd.Width - 34 - 90) 16
		mt.Anchor = anc true true true false
		local isArt = (r.type == 2)
		local tp = mkLabel hd (if isArt then "ART" else "TECH") 7.5 (if isArt then cArtText else (color 240 178 92)) bold:true align:#center
		tp.BackColor = dc (if isArt then cArtBg else cHover)
		place tp (hd.Width - 86) 16 46 22
		roundIt tp 11
		tp.Anchor = anc false true true false
		local chev = mkLabel hd (glyph (if isOpen then 0xE70E else 0xE70D)) 9 cSub align:#center
		chev.Font = iconFont 9
		place chev (hd.Width - 34) 15 24 24
		chev.Anchor = anc false true true false
		for l in #(nb, nm, mt, tp, chev) do (
			l.Tag = hd.Tag
			l.Cursor = hand()
			dotNet.addEventHandler l "Click" CB_onClick
		)
		if isOpen do (
			local y = 62
			-- номер и название
			local nf = mkField c r.num ("room.num|" + (i as string)) 12 y 52 32 align:#center
			local tf = mkField c r.name ("room.name|" + (i as string)) 70 y (420 - 70 - 12 - 76) 32 align:#left
			tf.Anchor = anc true true true false
			local rn = mkIcon c 0xE8AC "room.rename" cCard cText fsz:9
			place rn (420 - 12 - 70) (y + 1) 30 30
			roundIt rn 0
			rn.Anchor = anc false true true false
			local dl = mkIcon c 0xE74D ("room.del|" + (i as string)) cCard cSub fsz:9
			place dl (420 - 12 - 34) (y + 1) 30 30
			roundIt dl 0
			dl.Anchor = anc false true true false
			y += 40
			-- разрешение и тип
			local rl = mkLabel c "Разрешение" 8.5 cSub
			place rl 12 y 76 32
			mkField c (r.width as string) ("room.w|" + (i as string)) 88 y 66 32 align:#center
			local sw = mkIcon c 0xE8AB ("room.swap|" + (i as string)) cCard cText fsz:9
			place sw 158 (y + 2) 28 28
			roundIt sw 0
			mkField c (r.height as string) ("room.h|" + (i as string)) 190 y 66 32 align:#center
			local ts = mkSeg c #("Tech", "Art") r.type ("room.type|" + (i as string) + ":") (420 - 12 - 106) (y + 1) 50 h:24
			ts.Anchor = anc false true true false
			y += 40
			for k in camIdx do (
				camRow c k y
				y += 50
			)
			local ba = mkBtn c "+  Присвоить камеру" ("room.assign|" + (i as string)) cCard cText fsz:9
			place ba 8 (y + 2) (420 - 8 - 8 - 128) 32
			roundIt ba 16
			ba.Anchor = anc true true true false
			local bt = mkBtn c "Авто Tech" ("room.tech|" + (i as string)) cHover cText fsz:9
			place bt (420 - 8 - 122) (y + 2) 122 32
			roundIt bt 16
			bt.Anchor = anc false true true false
		)
		c
	),

	fn loneCard camIdx = (
		local h = 50 + camIdx.count * 50
		local c = mkCard h
		local t = mkLabel c "Без комнаты" 10 cText bold:true
		place t 14 8 300 20
		local s = mkLabel c "камеры очереди, имя которых не совпало ни с одной комнатой" 8 cSub
		place s 14 26 380 16
		s.Anchor = anc true true true false
		local y = 48
		for k in camIdx do (
			camRow c k y
			y += 50
		)
		c
	),

	fn buildRooms = (
		while openRooms.count < g.rows.count do append openRooms true
		-- панель действий над списком
		local tb = mkCard 34 bc:cBg
		local add = mkBtn tb "+  Комната" "room.add" cCard cText fsz:9
		place add 0 2 100 30
		roundIt add 15
		local imp = mkBtn tb "Из Batch Render" "rooms.import" cCard cText fsz:9
		place imp 106 2 118 30
		roundIt imp 15
		local anyOpen = false
		for k = 1 to g.rows.count do (if openRooms[k] do anyOpen = true)
		local allOn = true
		for r in g.rows do (if not r.enabledInBatch do allOn = false)
		local bc = mkBtn tb (if anyOpen then "Свернуть" else "Развернуть") "rooms.collapse" cBg cSub fsz:9
		place bc (420 - 84 - 4 - 84) 2 84 30
		bc.Anchor = anc false true true false
		local bo = mkBtn tb (if allOn then "Выкл все" else "Вкл все") "rooms.allOn" cCard cText fsz:9
		place bo (420 - 84) 2 84 30
		roundIt bo 15
		bo.Anchor = anc false true true false
		-- камеры по комнатам
		rowPanels = for k = 1 to camInfo.count collect undefined
		for i = 1 to g.rows.count do (
			local camIdx = for k = 1 to camInfo.count where camInfo[k][5] == i collect k
			roomCard i camIdx
		)
		local lone = for k = 1 to camInfo.count where camInfo[k][5] == 0 and (isValidNode g.camListNodes[k]) collect k
		if lone.count > 0 do loneCard lone
		local total = camInfo.count
		local onCnt = 0
		for inf in camInfo do (if inf[1] do onCnt += 1)
		if lastKind == #idle do setStatus ((total as string) + " камер  ·  в рендере " + (onCnt as string)) kind:#idle
	),

	/* ---------- окно камеры ---------- */

	fn buildEditor = (
		local c = g.camListNodes[editing]
		local top = mkCard 62 bc:cBg
		local acts = #(#(0xE714, "ed.view", "В вид"), #(0xE81D, "ed.select", "Выделить"), #(0xE8AB, "ed.replace", "На выделенную"))
		for k = 1 to 3 do (
			local b = mkPanel top cCard
			place b ((k - 1) * 142) 0 136 60
			roundIt b 12
			if k == 2 do b.Anchor = anc true true true false
			if k == 3 do b.Anchor = anc false true true false
			b.Tag = acts[k][2]
			b.Cursor = hand()
			dotNet.addEventHandler b "Click" CB_onClick
			local ic = mkLabel b (glyph acts[k][1]) 12 cText align:#center
			ic.Font = iconFont 12
			place ic 0 8 136 24
			ic.Anchor = anc true true true false
			local tx = mkLabel b acts[k][3] 8.5 cText align:#center
			place tx 0 34 136 18
			tx.Anchor = anc true true true false
			for l in #(ic, tx) do (
				l.Tag = b.Tag
				l.Cursor = hand()
				dotNet.addEventHandler l "Click" CB_onClick
			)
		)
		-- имя
		local cn = mkCard 104
		capt cn "ИМЯ" 12
		local nf = mkField cn edName "ed.name" 12 36 396 34 align:#left
		nf.Anchor = anc true true true false
		local hn = mkLabel cn "Номер и комната - от комнаты; при сортировке номер выравнивается сам." 8 cSub
		place hn 14 76 396 18
		hn.Anchor = anc true true true false
		-- разрешение
		local cr = mkCard 150
		capt cr "РАЗРЕШЕНИЕ" 12
		local ri = if editing <= camInfo.count then camInfo[editing][5] else 0
		local own = ri > 0 and (edW != g.rows[ri].width or edH != g.rows[ri].height)
		if own do (
			local pill = mkLabel cr "свой размер" 8 (color 240 178 92) bold:true align:#center
			pill.BackColor = dc (color 74 52 38)
			place pill (420 - 12 - 92) 10 92 22
			roundIt pill 11
			pill.Anchor = anc false true true false
		)
		-- поля Ш и В делят строку пополам, ⇄ между ними
		local half = (420 - 24 - 44) / 2
		local wf = mkField cr (edW as string) "ed.w" 12 38 half 38
		local sw = mkIcon cr 0xE8AB "ed.swap" cCard cText fsz:10
		place sw (12 + half + 5) 40 34 34
		roundIt sw 0
		local hf = mkField cr (edH as string) "ed.h" (12 + half + 44) 38 half 38
		for fx in #(#(wf, "Ш"), #(hf, "В")) do (
			local bx = fx[1]
			local tb = bx.Controls.Item[0]
			tb.Left = 32
			tb.Width = bx.Width - 40
			local l = mkLabel bx fx[2] 9 cSub
			place l 10 0 20 38
			l.BackColor = dc cInput
			l.BringToFront()
			local px = mkLabel bx "px" 8 cSub align:#right
			place px (bx.Width - 28) 0 20 38
			px.BackColor = dc cInput
			px.Anchor = anc false true true false
			px.BringToFront()
			tb.Width = bx.Width - 40 - 24
		)
		edHalf = #(wf, sw, hf)
		local chips = #("как у комнаты", "16:9", "3:2", "4:3", "1:1")
		local cw = #(110, 54, 46, 46, 46)
		local x = 12
		for k = 1 to chips.count do (
			local b = mkBtn cr chips[k] ("ed.ratio|" + (k as string)) cCard cText fsz:9
			place b x 88 cw[k] 28
			roundIt b 14
			x += cw[k] + 6
		)
		local hr = mkLabel cr "Базовое разрешение хранится в камере: масштаб не накапливается." 8 cSub
		place hr 14 122 396 18
		hr.Anchor = anc true true true false
		-- кадр и DOF
		local cf = mkCard 64
		capt cf "КАДР" 12
		local fh = mkLabel cf "Tech - 0, Art - кадр из настроек" 8 cSub
		place fh 14 32 200 18
		local st = mkStepper cf edFrame "ed.frame" (420 - 12 - 92 - 100) 17
		st.Anchor = anc false true true false
		local dl = mkLabel cf "DOF" 9 cText
		place dl (420 - 12 - 86) 17 36 30
		dl.Anchor = anc false true true false
		local dofOn = camDof c
		local tg = mkToggle cf dofOn "ed.dof" (420 - 12 - 44) 20
		tg.Anchor = anc false true true false
		-- постобработка
		local cp = mkCard 136
		capt cp "ПОСТОБРАБОТКА КАМЕРЫ" 12
		local hasOwn = false
		try (hasOwn = (isProperty c #colorMappingOverride) and c.colorMappingOverride) catch ()
		local pr = mkPanel cp cCard
		place pr 12 36 396 44
		roundIt pr 10
		pr.Anchor = anc true true true false
		local pn = mkLabel pr (filenameFromPath g.presetConfPath) 9 cText bold:true
		place pn 12 4 220 20
		pn.Anchor = anc true true true false
		local ps = mkLabel pr (if hasOwn then "свой Tone Mapping (override)" else "глобальные настройки Corona") 8 cSub
		place ps 12 22 220 16
		ps.Anchor = anc true true true false
		local pa = mkBtn pr "Применить" "ed.applyPreset" cHover cText fsz:8.5
		place pa (396 - 8 - 170) 8 84 28
		roundIt pa 14
		pa.Anchor = anc false true true false
		local pz = mkBtn pr "Сбросить" "ed.resetPreset" cCard cSub fsz:8.5
		place pz (396 - 8 - 80) 8 80 28
		roundIt pz 14
		pz.Anchor = anc false true true false
		local v1 = mkBtn cp "VFB → в камеру" "ed.vfbToCam" cCard cText fsz:9
		place v1 12 90 195 34
		roundIt v1 17
		local v2 = mkBtn cp "Камера → в VFB" "ed.camToVfb" cCard cText fsz:9
		place v2 213 90 195 34
		roundIt v2 17
		v2.Anchor = anc true true true false
	),

	/* ---------- вкладка «Генератор» ---------- */

	fn drawPlan w h = (
		local bmp = dotNetObject "System.Drawing.Bitmap" (w as integer) (h as integer)
		local gr = (dotNetClass "System.Drawing.Graphics").FromImage bmp
		try (
			gr.SmoothingMode = (dotNetClass "System.Drawing.Drawing2D.SmoothingMode").AntiAlias
			gr.Clear (dc cPanel)
			local pts = g.techRoomPoints
			local order = g.techWallOrder
			if pts.count == 4 and order.count == 4 do (
				local mn = [pts[1].x, pts[1].y]
				local mx = [pts[1].x, pts[1].y]
				for p in pts do (
					mn = [amin mn.x p.x, amin mn.y p.y]
					mx = [amax mx.x p.x, amax mx.y p.y]
				)
				local pad = 34.0
				local sc = amin ((w - pad * 2) / (amax 1.0 (mx.x - mn.x))) ((h - pad * 2) / (amax 1.0 (mx.y - mn.y)))
				local ox = (w - (mx.x - mn.x) * sc) / 2.0
				local oy = (h - (mx.y - mn.y) * sc) / 2.0
				local sp = for p in pts collect [ox + (p.x - mn.x) * sc, h - oy - (p.y - mn.y) * sc, 0.0]
				local cen = (sp[1] + sp[2] + sp[3] + sp[4]) / 4.0
				local arr = dotNet.ValueToDotNetObject (for p in sp collect (dotNetObject "System.Drawing.PointF" p.x p.y)) (dotNetClass "System.Drawing.PointF[]")
				local fb = dotNetObject "System.Drawing.SolidBrush" (dc cInput)
				gr.FillPolygon fb arr
				fb.Dispose()
				for k = 1 to 4 do (
					local s = order[k]
					local a = sp[s]
					local b = sp[(mod s 4) + 1]
					local pn = dotNetObject "System.Drawing.Pen" (dc wallCols[k]) (if k == 1 then 6.0 else 4.0)
					pn.StartCap = (dotNetClass "System.Drawing.Drawing2D.LineCap").Round
					pn.EndCap = (dotNetClass "System.Drawing.Drawing2D.LineCap").Round
					gr.DrawLine pn a.x a.y b.x b.y
					pn.Dispose()
					-- камеры стены: треугольники внутрь комнаты
					local n = g.techWallCounts[k]
					local mid = (a + b) / 2.0
					local inw = normalize (cen - mid)
					local dir = normalize (b - a)
					local cb = dotNetObject "System.Drawing.SolidBrush" (dc wallCols[k])
					for j = 1 to n do (
						local q = a + (b - a) * ((j - 0.5) / n) + inw * 18.0
						local tip = q + inw * 10.0
						local l1 = q + dir * 7.0
						local l2 = q - dir * 7.0
						local tri = dotNet.ValueToDotNetObject #((dotNetObject "System.Drawing.PointF" tip.x tip.y), (dotNetObject "System.Drawing.PointF" l1.x l1.y), (dotNetObject "System.Drawing.PointF" l2.x l2.y)) (dotNetClass "System.Drawing.PointF[]")
						gr.FillPolygon cb tri
					)
					-- метка стены снаружи
					local o = mid - inw * 16.0
					gr.FillEllipse cb (o.x - 7) (o.y - 7) 14 14
					cb.Dispose()
				)
			)
		)
		catch (format "CAMERA BATCH план: %\n" (getCurrentException()))
		gr.Dispose()
		bmp
	),

	fn redrawPlan = (
		if planBox == undefined do return undefined
		try (
			local old = planBox.Image
			planBox.Image = CL_hold (drawPlan planBox.Width planBox.Height) slot:"cb_plan"
			if old != undefined do old.Dispose()
		)
		catch ()
	),

	fn buildGenerator = (
		if g.rows.count == 0 do return undefined
		local ai = g.activeTechRowIdx
		if ai < 1 or ai > g.rows.count do (ai = 1; g.activeTechRowIdx = 1)
		local r = g.rows[ai]
		-- комната и сплайн
		local cr = mkCard 92
		local pv = mkIcon cr 0xE76B "gen.room|-1" cCard cText fsz:9
		place pv 12 12 30 32
		roundIt pv 9
		local rnm = roomPrefix ai
		local rl = mkLabel cr (if rnm == "" then "Комната без названия" else rnm) 10 cText bold:true align:#center
		rl.BackColor = dc cCard
		place rl 46 12 (420 - 92) 32
		roundIt rl 9
		rl.Anchor = anc true true true false
		local nx = mkIcon cr 0xE76C "gen.room|1" cCard cText fsz:9
		place nx (420 - 42) 12 30 32
		roundIt nx 9
		nx.Anchor = anc false true true false
		local hasSpl = isValidNode g.techSplineNode
		local sb = mkBtn cr (if hasSpl then ("Сплайн: " + g.techSplineNode.name + "   (сменить)") else "Выбрать замкнутый сплайн комнаты") "gen.pick" (if hasSpl then cInput else cHover) cText fsz:9
		place sb 12 52 396 30
		roundIt sb 9
		sb.Anchor = anc true true true false
		-- план
		local cp = mkCard 214
		planBox = dotNetObject "System.Windows.Forms.PictureBox"
		place planBox 8 8 404 198
		planBox.Anchor = anc true true true false
		planBox.BackColor = dc cPanel
		cp.Controls.Add planBox
		if g.techRoomPoints.count != 4 do (
			local hint = mkLabel planBox (if hasSpl then "Сплайн должен быть замкнутым прямоугольником комнаты" else "Выбери сплайн комнаты - здесь появится план") 9 cSub align:#center
			place hint 0 0 404 198
			hint.Anchor = anc true true true true
		)
		-- стены
		local cw = mkCard (12 + 4 * 46)
		for k = 1 to 4 do (
			local y = 8 + (k - 1) * 46
			local bar = mkPanel cw wallCols[k]
			place bar 14 (y + 8) 4 26
			local side = "-"
			local lenMm = 0
			if g.techWallOrder.count == 4 do (
				local s = g.techWallOrder[k]
				side = g.getWallSideName g.techRoomPoints s g.techRoomCenter
				lenMm = ((g.worldToMm (distance g.techRoomPoints[s] g.techRoomPoints[g.nextIdx s 4])) + 0.5) as integer
			)
			local t = mkLabel cw ("Стена " + (k as string) + "  ·  " + side + (if k == 1 then "  ·  старт" else "")) 9.5 cText bold:true
			place t 28 (y + 4) 260 20
			t.Anchor = anc true true true false
			local l = mkLabel cw (if lenMm > 0 then ((lenMm as string) + " мм") else "длина неизвестна") 8 cSub
			place l 28 (y + 23) 260 16
			local st = mkStepper cw g.techWallCounts[k] ("gen.wall|" + (k as string) + ":") (420 - 12 - 92) (y + 6)
			st.Anchor = anc false true true false
		)
		local sh = mkBtn flow "↻   Стартовая стена - сдвинуть по часовой" "gen.shift" cCard cText fsz:9
		sh.Size = sz 420 32
		sh.Margin = dotNetObject "System.Windows.Forms.Padding" 0 0 0 10
		sh.Name = "gen.shift"
		-- параметры камеры
		local cc = mkCard 312
		capt cc "КАМЕРА" 12
		local defs = #(#("Фокусное расстояние, мм", g.techFocalLength, "gen.focal"), #("Высота камеры, мм", g.techAxisHeightMm, "gen.camH"), \
			#("Высота потолка, мм", g.techRoomHeightMm, "gen.ceil"), #("Поля кадра, %", g.techFramePadding, "gen.pad"))
		for k = 1 to defs.count do (
			local y = 36 + (k - 1) * 38
			local l = mkLabel cc defs[k][1] 9.5 cText
			place l 14 y 250 32
			l.Anchor = anc true true true false
			local v = defs[k][2]
			local f = mkField cc (if (v - (floor v)) < 0.001 then ((v as integer) as string) else (v as string)) defs[k][3] (420 - 12 - 96) y 96 32
			f.Anchor = anc false true true false
		)
		capt cc "РАССТАНОВКА" 192
		local sg = mkSeg cc #("Авто", "Только внутри", "За стеной") g.techPlacementMode "gen.place" 12 214 130 h:28
		local ph = mkLabel cc "Авто: камера внутри, а если стена не влезает в кадр - за стеной с Near Clip." 8 cSub
		place ph 14 250 396 18
		ph.Anchor = anc true true true false
		optionText cc "Высота кадра под пропорции стены" "" 278
		local tg = mkToggle cc g.techAutoWallAspect "gen.aspect" (420 - 12 - 44) 276
		tg.Anchor = anc false true true false
		local total = 0
		for n in g.techWallCounts do total += n
		if lastKind == #idle do setStatus ((total as string) + " камер  ·  прежние Tech этой комнаты заменятся") kind:#idle
	),

	/* ---------- вкладка «Постобработка» ---------- */

	fn buildPost = (
		local cp = mkCard 214
		capt cp "ПРЕСЕТ CORONA (.CONF)" 12
		local pf = mkField cp g.presetConfPath "post.conf" 12 36 (420 - 24 - 90) 38 align:#left
		pf.Anchor = anc true true true false
		local br = mkBtn cp "Обзор…" "post.browse" cCard cText fsz:9
		place br (420 - 12 - 82) 36 82 38
		roundIt br 10
		br.Anchor = anc false true true false
		optionText cp "Сразу ставить новым камерам" "" 86
		local tg = mkToggle cp g.autoApplyPreset "post.auto" (420 - 12 - 44) 84
		tg.Anchor = anc false true true false
		local al = mkLabel cp "Применить пресет к" 8.5 cSub
		place al 14 118 300 18
		local sg = mkSeg cp #("Камере", "Комнате", "Всем") postScope "post.scope" 12 140 86 h:28
		local ap = mkBtn cp "Применить" "post.apply" cAccent cAccentText bold:true fsz:9.5
		place ap (420 - 12 - 110) 140 110 34
		roundIt ap 17
		ap.Anchor = anc false true true false
		local rz = mkBtn cp "Сбросить у выбранной камеры (глобальные настройки Corona)" "post.reset" cPanel cSub fsz:8.5
		rz.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleLeft
		place rz 12 182 396 22
		rz.Anchor = anc true true true false
		-- VFB
		local cv = mkCard 194
		capt cv "TONE MAPPING И VFB" 12
		local vf = #(#("VFB → в камеру", "запечь текущий Tone Mapping в выбранную камеру", "post.vfbToCam"), \
			#("Камера → в VFB", "открыть Tone Mapping камеры для правки", "post.camToVfb"), \
			#("VFB → в файл .conf", "перезаписать пресет текущими настройками", "post.vfbToConf"))
		for k = 1 to 3 do (
			local y = 36 + (k - 1) * 52
			local b = mkPanel cv cCard
			place b 12 y 396 46
			roundIt b 12
			b.Anchor = anc true true true false
			b.Tag = vf[k][3]
			b.Cursor = hand()
			dotNet.addEventHandler b "Click" CB_onClick
			local t = mkLabel b vf[k][1] 9.5 cText bold:true
			place t 14 4 360 20
			local s = mkLabel b vf[k][2] 8 cSub
			place s 14 23 360 18
			s.Anchor = anc true true true false
			for l in #(t, s) do (
				l.Tag = b.Tag
				l.Cursor = hand()
				dotNet.addEventHandler l "Click" CB_onClick
			)
		)
		-- масштаб
		local cs = mkCard 160
		capt cs "МАСШТАБ РАЗРЕШЕНИЯ" 12
		local now = mkLabel cs ("сейчас ×" + (g.resMultiplier as string)) 8.5 cSub align:#right
		place now (420 - 12 - 140) 12 140 18
		now.Anchor = anc false true true false
		local mults = #(0.5, 0.75, 1.0, 1.5, 2.0)
		local names = #("×0.5", "×0.75", "×1", "×1.5", "×2")
		for k = 1 to 5 do (
			local sel = (abs (mults[k] - scaleMult)) < 0.001
			local b = mkBtn cs names[k] ("post.mult|" + (k as string)) (if sel then cAccent else cCard) (if sel then cAccentText else cText) bold:sel fsz:9.5
			place b (12 + (k - 1) * 58) 38 54 34
			roundIt b 10
		)
		local cf = mkField cs (scaleMult as string) "post.custom" (12 + 5 * 58) 38 70 34 align:#center
		local sg2 = mkSeg cs #("Всем", "Комнате", "Камере") scaleScope "post.sscope" 12 84 86 h:28
		local sb = mkBtn cs "Применить" "post.scale" cHover cText bold:true fsz:9.5
		place sb (420 - 12 - 110) 84 110 34
		roundIt sb 17
		sb.Anchor = anc false true true false
		local hs = mkLabel cs "Считается от базового разрешения камеры: ×2, потом ×1 вернёт исходный размер." 8 cSub
		place hs 14 128 396 18
		hs.Anchor = anc true true true false
	),

	/* ---------- вкладка «Настройки» ---------- */

	fn buildSettings = (
		local co = mkCard 176
		capt co "ВЫВОД" 12
		local odf = mkField co g.outDir "set.outDir" 12 36 (420 - 24 - 90) 36 align:#left
		odf.Anchor = anc true true true false
		local ob = mkBtn co "Папка…" "outdir" cCard cText fsz:9
		place ob (420 - 12 - 82) 36 82 36
		roundIt ob 10
		ob.Anchor = anc false true true false
		local fl = mkLabel co "Формат" 9.5 cText
		place fl 14 82 120 30
		local fs = mkSeg co #("JPG", "PNG", "TIF", "EXR", "CXR") g.extIdx "fmt" (420 - 12 - 206) 80 40 h:28
		fs.Anchor = anc false true true false
		optionText co "«_» перед номером кадра" "" 122
		local tu = mkToggle co g.addUnderscore "set.underscore" (420 - 12 - 44) 120
		tu.Anchor = anc false true true false
		local ex = mkLabel co ("Файл:  " + (if g.outDir == "" then "<папка сцены>" else (filenameFromPath g.outDir)) + "\\1_Комната_Tech_1" + (if g.addUnderscore then "_" else "") + "0000" + g.extList[g.extIdx]) 8 cSub
		ex.BackColor = dc cInput
		place ex 12 148 396 22
		roundIt ex 7
		ex.Anchor = anc true true true false
		-- камеры
		local cc = mkCard 226
		capt cc "КАМЕРЫ" 12
		optionText cc "Авто-DOF" "Art - с DOF, Tech - без" 36
		local t1 = mkToggle cc g.autoDOF "set.dof" (420 - 12 - 44) 40
		t1.Anchor = anc false true true false
		optionText cc "Кадр для Art-камер" "Tech рендерятся с кадра 0" 82
		local sf = mkStepper cc g.artFrame "set.artFrame" (420 - 12 - 92) 84
		sf.Anchor = anc false true true false
		optionText cc "Разрешение по камере" "при входе в камеру + Safe Frame" 128
		local t2 = mkToggle cc g.autoCamRes "set.camRes" (420 - 12 - 44) 132
		t2.Anchor = anc false true true false
		optionText cc "Лимит широкой стороны, px" "для новых и присвоенных камер" 174
		local mf = mkField cc (g.maxDim as string) "set.maxDim" (420 - 12 - 44 - 8 - 70) 176 70 32 align:#center
		mf.Anchor = anc false true true false
		local t3 = mkToggle cc g.useMaxDim "set.useMax" (420 - 12 - 44) 180
		t3.Anchor = anc false true true false
		-- очередь
		local cq = mkCard 168
		capt cq "ОЧЕРЕДЬ BATCH RENDER" 12
		local sa = mkBtn cq "Внести все камеры сцены в очередь" "set.syncAll" cCard cText fsz:9.5
		place sa 12 36 396 38
		roundIt sa 12
		sa.Anchor = anc true true true false
		optionText cq "Сортировать при открытии окна" "переименовывает камеры 1..N - лучше кнопкой" 84
		local t4 = mkToggle cq sortOnOpen "set.sortOpen" (420 - 12 - 44) 88
		t4.Anchor = anc false true true false
		local tb = mkBtn cq "Кнопка CAMERA BATCH на панель инструментов" "set.toolbar" cPanel cSub fsz:8.5
		tb.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleLeft
		place tb 12 130 396 24
		tb.Anchor = anc true true true false
	),

	/* ---------- сборка ---------- */

	-- ширина карточек под ширину окна
	fn resizeCards = (
		if flow == undefined do return undefined
		heldNow = held[viewNow]
		local w = flow.ClientSize.Width - 24
		if w < 200 do w = 200
		flow.SuspendLayout()
		for i = 0 to flow.Controls.Count - 1 do (
			local c = flow.Controls.Item[i]
			if c.Width != w do (
				c.Width = w
				if (c.Tag as string) == "card" or c.Name == "gen.shift" do roundIt c (if c.Height > 40 then 14 else 16)
			)
		)
		flow.ResumeLayout()
		-- Ш и В в окне камеры делят строку пополам
		if viewNow == 5 and edHalf.count == 3 do (
			try (
				local half = (w - 24 - 44) / 2
				for k in #(1, 3) do (
					local bx = edHalf[k]
					bx.Width = half
					bx.Left = if k == 1 then 12 else (12 + half + 44)
					roundIt bx 8
				)
				edHalf[2].Left = 12 + half + 5
			)
			catch ()
		)
		if viewNow == 2 and planBox != undefined do redrawPlan()
	),

	-- окно растянули
	fn onResize = (
		if not ready do return undefined
		layoutTabs()
		resizeCards()
		-- ленты других вкладок подгонятся, когда их откроют
		for k = 1 to 5 where k != viewNow do (if flows[k] != undefined do flows[k].Tag = "resize")
	),

	-- собрать ленту вида v заново
	fn buildView v = (
		local fl = flows[v]
		heldNow = #()
		held[v] = heldNow
		flow = fl
		fl.SuspendLayout()
		for i = fl.Controls.Count - 1 to 0 by -1 do (local c = fl.Controls.Item[i]; fl.Controls.RemoveAt i; try (c.Dispose()) catch ())
		if v == 2 do planBox = undefined
		if v == 5 do edHalf = #()
		try (
			case v of (
				1: buildRooms()
				2: buildGenerator()
				3: buildPost()
				4: buildSettings()
				5: buildEditor()
			)
		)
		catch (format "CAMERA BATCH вкладка %: %\n" v (getCurrentException()))
		fl.ResumeLayout()
		dirtyView[v] = false
		fl.Tag = ""
	),

	-- показать текущий вид; пересобирается только то, что устарело
	fn showView = (
		if root == undefined or not ready do return undefined
		busy = true
		try (
			if editing > camInfo.count or (editing > 0 and not (isValidNode g.camListNodes[editing])) do editing = 0
			local v = if editing > 0 then 5 else tab
			local hk = editing
			if hk != headKey do (buildHeader(); headKey = hk)
			outRow.Visible = (v == 1)
			tabBar.Visible = (v != 5)
			if v != 5 do paintTabs()
			if dirtyView[v] or v == 5 do buildView v
			if v != viewNow do (
				for k = 1 to 5 do (if flows[k] != undefined do flows[k].Visible = (k == v))
				viewNow = v
			)
			flow = flows[v]
			if v != footKey do (
				case v of (
					5: buildFooter #(#("Удалить", "ed.delete", #danger), #("Отмена", "ed.back", false), #("Сохранить", "ed.save", true))
					1: buildFooter #(#("Сортировать", "sort", false), #("Batch Render", "batch", true))
					2: buildFooter #(#("Создать Tech-камеры", "gen.create", true))
					default: buildFooter #(#("Batch Render", "batch", true))
				)
				footKey = v
			)
			resizeCards()
		)
		catch (format "CAMERA BATCH окно: %\n" (getCurrentException()))
		busy = false
		dirty = false
	),

	fn markAll = (for k = 1 to 5 do dirtyView[k] = true),

	-- список камер изменился (вызывает контроллер)
	fn onData = (
		if not ready do return undefined
		collectCams()
		markAll()
		if busy then dirty = true else showView()
	),

	-- данные генератора изменились (вызывает контроллер)
	fn onTech = (
		if not ready do return undefined
		dirtyView[2] = true
		if not busy and viewNow == 2 do showView()
	),

	fn openEditor idx = (
		if idx < 1 or idx > g.camListNodes.count do return undefined
		local c = g.camListNodes[idx]
		if not (isValidNode c) do return undefined
		paintRow g.selIdx false
		g.selIdx = idx
		editing = idx
		edName = c.name
		local inf = camInfo[idx]
		edW = inf[2]
		edH = inf[3]
		edFrame = inf[4]
		showView()
	),

	-- одна комната свернулась или развернулась: меняем только её карточку
	fn replaceRoomCard i = (
		local fl = flows[1]
		if fl == undefined or dirtyView[1] do return false
		local pos0 = -1
		for k = 0 to fl.Controls.Count - 1 do (if (fl.Controls.Item[k]).Name == ("room" + (i as string)) do pos0 = k)
		if pos0 < 0 do return false
		flow = fl
		heldNow = held[1]
		fl.SuspendLayout()
		local camIdx = for k = 1 to camInfo.count where camInfo[k][5] == i collect k
		local old = fl.Controls.Item[pos0]
		local nc = roomCard i camIdx
		fl.Controls.SetChildIndex nc pos0
		fl.Controls.Remove old
		try (old.Dispose()) catch ()
		fl.ResumeLayout()
		resizeCards()
		true
	),

	-- комнаты из готовой очереди Batch Render: камеры вида «1_Коридор_Tech_3» / «3_Гостиная_2»
	-- группируются по «номер_название», для каждой новой группы создаётся комната
	-- с разрешением и типом её первой камеры. Камеры не трогаются и не переименовываются.
	fn importFromBatch = (
		local found = #()     -- #(префикс, ширина, высота, tech?, камер, хоть одна включена?)
		for i = 1 to batchRenderMgr.numViews do (
			local v = batchRenderMgr.GetView i
			local c = v.camera
			if isValidNode c do (
				local parsed = g.parseCameraName c.name
				local pre = parsed[5]
				if pre != "" and pre != c.name do (
					local k = 0
					for j = 1 to found.count while k == 0 do (if (stricmp found[j][1] pre) == 0 do k = j)
					if k == 0 then (
						local w = if v.width != undefined and v.width > 0 then v.width else renderWidth
						local h = if v.height != undefined and v.height > 0 then v.height else renderHeight
						append found #(pre, w, h, (parsed[3] == 0), 1, v.enabled)
					)
					else (
						found[k][5] += 1
						if v.enabled do found[k][6] = true
					)
				)
			)
		)
		if found.count == 0 do return 0
		-- пустые заготовки комнат (без названия) больше не нужны
		for i = g.rows.count to 1 by -1 do (if g.rows[i].name == "" and g.rows.count > 1 do deleteItem g.rows i)
		if g.rows.count == 1 and g.rows[1].name == "" do deleteItem g.rows 1
		local added = 0
		for fd in found do (
			local exists = false
			for r in g.rows do (if (stricmp (g.makePrefix r.num r.name) fd[1]) == 0 do exists = true)
			if not exists do (
				local pre = fd[1]
				local num = ""
				local nm = pre
				local us = findString pre "_"
				if us != undefined and us > 1 and ((substring pre 1 (us - 1)) as integer) != undefined do (
					num = substring pre 1 (us - 1)
					nm = substring pre (us + 1) -1
				)
				nm = substituteString nm "_" " "
				local row = AutoTechRoomRow enabledInBatch:fd[6] num:num name:nm type:(if fd[4] then 1 else 2) \
					width:fd[2] height:fd[3] savedPrefix:pre savedW:fd[2] savedH:fd[3]
				-- по порядку номеров
				local n = num as integer
				local at2 = g.rows.count + 1
				if n != undefined do (
					for i = g.rows.count to 1 by -1 do (
						local rn = g.rows[i].num as integer
						if rn != undefined and rn > n do at2 = i
					)
				)
				insertItem row g.rows at2
				added += 1
			)
		)
		if g.rows.count == 0 do append g.rows (AutoTechRoomRow num:"1" name:"")
		openRooms = for r in g.rows collect false
		g.activeTechRowIdx = 1
		g.saveToScene()
		added
	),

	/* ---------- действия ---------- */

	fn setField key txt = (
		local a = filterString key "|"
		local k = a[1]
		local idx = if a.count > 1 then (a[2] as integer) else 0
		local num = (substituteString txt "," ".") as float
		local ival = if num != undefined then (num as integer) else undefined
		local rr = if idx != undefined and idx >= 1 and idx <= g.rows.count then g.rows[idx] else undefined
		if k == "room.num" and rr != undefined then (rr.num = trimLeft (trimRight txt); g.saveToScene(); onData())
		else if k == "room.name" and rr != undefined then (rr.name = trimLeft (trimRight txt); g.saveToScene(); onData())
		else if k == "room.w" and rr != undefined and ival != undefined then (rr.width = ival; g.saveToScene())
		else if k == "room.h" and rr != undefined and ival != undefined then (rr.height = ival; g.saveToScene())
		else if k == "ed.name" then edName = txt
		else if k == "ed.w" and ival != undefined then edW = ival
		else if k == "ed.h" and ival != undefined then edH = ival
		else if k == "gen.focal" and num != undefined then (g.techFocalLength = num; g.saveToScene())
		else if k == "gen.camH" and num != undefined then (g.techAxisHeightMm = num; g.saveToScene())
		else if k == "gen.ceil" and num != undefined then (g.techRoomHeightMm = num; g.saveToScene())
		else if k == "gen.pad" and num != undefined then (g.techFramePadding = num; g.saveToScene())
		else if k == "post.conf" then (g.presetConfPath = txt; g.saveToScene())
		else if k == "post.custom" and num != undefined and num > 0.05 then (scaleMult = num; onData())
		else if k == "set.outDir" then (g.outDir = txt; g.saveToScene())
		else if k == "set.maxDim" and ival != undefined then (g.maxDim = ival; g.saveToScene())
	),

	fn selCamRoom = (
		if g.selIdx >= 1 and g.selIdx <= camInfo.count then camInfo[g.selIdx][5] else 0
	),

	fn act tag = (
		local a = filterString tag "|"
		if a.count == 0 do return undefined
		local k = a[1]
		local arg = if a.count > 1 then a[2] else ""
		local arg2 = if a.count > 2 then a[3] else ""
		local n = (substituteString arg ":" "") as integer
		busy = true
		dirty = false
		local mode = #view
		try (
			case k of (
				"tab": (
					tab = n
					editing = 0
					lastKind = #idle
					savePrefs()
					mode = #light
					if tab == 2 and techStale do (techStale = false; g.refreshTechGeneratorUI())
				)
				"help": (
					mode = #none
					messageBox ("CAMERA BATCH " + version + "\n\n" + \
						"Комнаты: у каждой комнаты свои камеры. Галочка - в рендер, клик по заголовку - свернуть.\n" + \
						"«Присвоить камеру» - выделенная камера (или вид) станет камерой комнаты с её разрешением.\n" + \
						"«Из Batch Render» - комнаты собираются из готовой очереди: камеры 1_Коридор_Tech_3, 3_Гостиная_2 и т. п. раскладываются по комнатам.\n" + \
						"У камеры: ▶ в вид, ⚙ настроить (имя, разрешение, кадр, DOF, пресет), корзина - убрать.\n\n" + \
						"Генератор: выбери замкнутый сплайн комнаты, задай число камер на каждой стене и создай Tech-камеры.\n" + \
						"Постобработка: пресет .conf, обмен с VFB и масштаб разрешения.\n" + \
						"Настройки: папка и формат рендеров, DOF, кадр Art, лимит стороны.\n\n" + \
						"Сортировать - упорядочить Batch Render по комнатам и выровнять номера 1..N.") title:"CAMERA BATCH"
				)
				"sync": (
					local sceneCams = for c in cameras where classOf c != Targetobject collect c
					if sceneCams.count == 0 then setStatus "В сцене нет камер" kind:#err
					else (
						for c in sceneCams do (
							local parsed = g.parseCameraName c.name
							g.applyCoronaDOF c (parsed[3] == 0)
							g.addOrUpdateCameraInBatch c
						)
						g.sortBatchRenderQueue()
						g.refreshBatchRenderUI()
						g.refreshPreviewListUI()
						setStatus ("Камер в очереди: " + (sceneCams.count as string))
					)
				)
				"outdir": (
					local d = getSavePath caption:"Папка для рендеров" initialDir:g.outDir
					if d != undefined do (g.outDir = d; g.saveToScene(); setStatus ("Папка рендеров: " + d))
				)
				"fmt": (g.extIdx = n; g.saveToScene(); mode = #out)
				"sort": (
					if g.sortBatchRenderQueue() then (
						g.refreshPreviewListUI()
						g.refreshBatchRenderUI()
						setStatus "Очередь отсортирована, номера выровнены 1..N"
					)
					else setStatus "В Batch Render пока нет камер" kind:#err
				)
				"batch": (mode = #none; g.refreshBatchRenderUI())
				-- комнаты
				"room.add": (
					local defW = if g.rows.count > 0 then g.rows[g.rows.count].width else 1800
					local defH = if g.rows.count > 0 then g.rows[g.rows.count].height else 1350
					append g.rows (AutoTechRoomRow enabledInBatch:true num:((g.rows.count + 1) as string) name:"" type:1 width:defW height:defH savedPrefix:"" savedW:defW savedH:defH)
					append openRooms true
					g.saveToScene()
					dirty = true
					setStatus "Добавлена комната: впиши название"
				)
				"room.del": (
					if g.rows.count <= 1 then setStatus "Последнюю комнату удалить нельзя" kind:#err
					else if queryBox ("Удалить комнату «" + (roomPrefix n) + "» из списка?\nКамеры останутся в сцене и в очереди.") title:"CAMERA BATCH" do (
						deleteItem g.rows n
						if n <= openRooms.count do deleteItem openRooms n
						if g.activeTechRowIdx > g.rows.count do g.activeTechRowIdx = g.rows.count
						g.saveToScene()
						dirty = true
					)
				)
				"rooms.import": (
					if batchRenderMgr.numViews == 0 then setStatus "В Batch Render нет камер" kind:#err
					else (
						local cnt = importFromBatch()
						g.refreshPreviewListUI()
						g.refreshTechGeneratorUI()
						dirty = true
						setStatus (if cnt > 0 then ("Из Batch Render добавлено комнат: " + (cnt as string)) else "Все комнаты из Batch Render уже есть в списке")
					)
				)
				"room.open": (if n <= openRooms.count do openRooms[n] = not openRooms[n]; mode = #card)
				"rooms.collapse": (
					local anyOpen = false
					for o in openRooms do (if o do anyOpen = true)
					for i = 1 to openRooms.count do openRooms[i] = not anyOpen
				)
				"room.on": (
					local st = not g.rows[n].enabledInBatch
					local cnt = g.setRoomBatchRenderEnabled n st
					setStatus ("Комната " + (roomPrefix n) + ": " + (if st then "в рендере" else "выключена") + " (" + (cnt as string) + " камер)")
				)
				"rooms.allOn": (
					local allOn = true
					for r in g.rows do (if not r.enabledInBatch do allOn = false)
					g.setAllRoomsBatchRenderEnabled (not allOn)
				)
				"room.swap": (
					local r = g.rows[n]
					local t = r.width
					r.width = r.height
					r.height = t
					g.saveToScene()
				)
				"room.type": (
					local tv = arg2 as integer
					if n != undefined and tv != undefined do (g.rows[n].type = tv; g.saveToScene())
				)
				"room.rename": say (g.applyRoomChanges())
				"room.assign": say (g.assignCameraToRow n)
				"room.tech": (g.activeTechRowIdx = n; tab = 2; g.refreshTechGeneratorUI())
				-- камеры
				"cam.sel": (
					paintRow g.selIdx false
					g.selIdx = n
					paintRow n true
					local ri = if n >= 1 and n <= camInfo.count then camInfo[n][5] else 0
					if ri > 0 and ri != g.activeTechRowIdx do (g.activeTechRowIdx = ri; techStale = true; dirtyView[2] = true)
					mode = #none
				)
				"cam.on": (g.selIdx = n; say (g.toggleSelectedCamBatchEnabled()))
				"cam.jump": (g.selIdx = n; say (g.jumpToPreviewCam n))
				"cam.edit": (busy = false; openEditor n; mode = #none)
				"cam.remove": (say (g.removePreviewCamFromList n))
				-- окно камеры
				"ed.back": (editing = 0; mode = #light)
				"ed.save": (
					local msg = g.saveEditedPreviewCam editing edName edW edH edFrame
					say msg
					editing = 0
				)
				"ed.delete": (say (g.removePreviewCamFromList editing); editing = 0)
				"ed.view": (mode = #none; say (g.jumpToPreviewCam editing))
				"ed.select": (mode = #none; local c = g.camListNodes[editing]; if isValidNode c do (select c; setStatus ("Выделена: " + c.name)))
				"ed.replace": (say (g.replacePreviewCamWithSelected editing); editing = 0)
				"ed.swap": (local t = edW; edW = edH; edH = t)
				"ed.ratio": (
					if n == 1 then (
						local ri = roomOfCam g.camListNodes[editing]
						if ri > 0 do (edW = g.rows[ri].width; edH = g.rows[ri].height)
					)
					else (
						local rat = #(1.0, 16.0 / 9.0, 1.5, 4.0 / 3.0, 1.0)
						local longSide = amax edW edH
						if edW >= edH then (edW = longSide; edH = (longSide / rat[n] + 0.5) as integer)
						else (edH = longSide; edW = (longSide / rat[n] + 0.5) as integer)
					)
				)
				"ed.frame": (edFrame = amax 0 (edFrame + n))
				"ed.dof": (
					local c = g.camListNodes[editing]
					local cur = camDof c
					for p in #(#enableDOF, #dofEnable, #useDof) do (try (if isProperty c p do setProperty c p (not cur)) catch ())
				)
				"ed.applyPreset": (g.selIdx = editing; say (g.applyPresetToSelectedCamera()))
				"ed.resetPreset": (g.selIdx = editing; say (g.resetSelectedCameraPreset()))
				"ed.vfbToCam": (g.selIdx = editing; say (g.bakeVfbToneMappingToSelectedCamera()))
				"ed.camToVfb": (g.selIdx = editing; say (g.loadCamToneMappingToVfb()))
				-- генератор
				"gen.room": (
					local c = g.rows.count
					g.activeTechRowIdx = (mod (g.activeTechRowIdx - 1 + n + c) c) as integer + 1
					g.refreshTechGeneratorUI()
				)
				"gen.pick": (
					local picked = pickObject prompt:"Выбери замкнутый сплайн комнаты" filter:CB_shapeFilter
					if picked != undefined do (
						g.rows[g.activeTechRowIdx].splineHandle = picked.handle
						g.saveToScene()
						g.refreshTechGeneratorUI()
						setStatus ("Сплайн комнаты: " + picked.name)
					)
				)
				"gen.shift": say (g.shiftStartWallClockwise())
				"gen.wall": (
					local w = n
					local d = arg2 as integer
					if w != undefined and d != undefined do (
						local v = amax 0 (amin 10 (g.techWallCounts[w] + d))
						g.techWallCounts[w] = v
						setProperty g.rows[g.activeTechRowIdx] ("w" + (w as string) + "Count") v
						g.saveToScene()
					)
				)
				"gen.place": (g.techPlacementMode = n; g.saveToScene())
				"gen.aspect": (g.techAutoWallAspect = not g.techAutoWallAspect; g.saveToScene())
				"gen.create": say (g.generateAutoTechCamerasForRow g.activeTechRowIdx)
				-- постобработка
				"post.browse": (
					local f = getOpenFileName caption:"Пресет постобработки Corona (*.conf)" types:"Corona Preset (*.conf)|*.conf|All files (*.*)|*.*|" initialDir:g.presetConfPath
					if f != undefined do (g.presetConfPath = f; g.saveToScene())
				)
				"post.auto": (g.autoApplyPreset = not g.autoApplyPreset; g.saveToScene())
				"post.scope": postScope = n
				"post.apply": (
					if postScope == 1 then say (g.applyPresetToSelectedCamera())
					else if postScope == 2 then (
						local ri = selCamRoom()
						if ri == 0 do ri = g.activeTechRowIdx
						say (g.applyPresetToRoomCameras ri)
					)
					else say (g.applyPresetToAllCameras())
				)
				"post.reset": say (g.resetSelectedCameraPreset())
				"post.vfbToCam": say (g.bakeVfbToneMappingToSelectedCamera())
				"post.camToVfb": say (g.loadCamToneMappingToVfb())
				"post.vfbToConf": say (g.saveVfbToPresetConfFile())
				"post.mult": (local mults = #(0.5, 0.75, 1.0, 1.5, 2.0); scaleMult = mults[n])
				"post.sscope": scaleScope = n
				"post.scale": (
					local ri = selCamRoom()
					if ri > 0 do g.activeTechRowIdx = ri
					local sc = #(#all, #room, #selected)
					say (g.scaleResolutionsByMultiplier scaleMult targetScope:sc[scaleScope])
				)
				-- настройки
				"set.underscore": (g.addUnderscore = not g.addUnderscore; g.saveToScene())
				"set.dof": (g.autoDOF = not g.autoDOF; g.saveToScene())
				"set.artFrame": (g.artFrame = amax 0 (g.artFrame + n); g.saveToScene())
				"set.camRes": (
					g.autoCamRes = not g.autoCamRes
					g.saveToScene()
					if g.autoCamRes and (viewport.getCamera() != undefined) do g.syncViewportToCameraResolution (viewport.getCamera()) fromRedraw:false
				)
				"set.useMax": (g.useMaxDim = not g.useMaxDim; g.saveToScene())
				"set.sortOpen": (sortOnOpen = not sortOnOpen; savePrefs())
				"set.syncAll": (busy = false; act "sync"; mode = #none)
				"set.toolbar": (mode = #none; g.installToolbarMacro showMsg:true)
				default: mode = #none
			)
		)
		catch (
			local err1 = getCurrentException()
			format "CAMERA BATCH «%»: %\n" tag err1
			setStatus ("Ошибка: " + err1) kind:#err
		)
		busy = false
		if dirty then (collectCams(); markAll(); showView())
		else (
			case mode of (
				#view: (dirtyView[(if editing > 0 then 5 else tab)] = true; showView())
				#light: showView()
				#card: (if not (replaceRoomCard n) do (dirtyView[1] = true; showView()))
				#out: (buildOutRow(); dirtyView[4] = true; showView())
				default: ()
			)
		)
	),

	/* ---------- окно ---------- */

	fn build rootCtl = (
		root = rootCtl
		root.BackColor = dc cBg
		local Dock = dotNetClass "System.Windows.Forms.DockStyle"
		head = mkPanel undefined cPanel
		head.Height = 58
		head.Dock = Dock.Top
		outRow = mkPanel undefined cBg
		outRow.Height = 50
		outRow.Dock = Dock.Top
		tabBar = mkPanel undefined cBg
		tabBar.Height = 52
		tabBar.Dock = Dock.Top
		foot = mkPanel undefined cBg
		foot.Height = 66
		foot.Dock = Dock.Bottom
		content = mkPanel undefined cBg
		content.Dock = Dock.Fill
		for k = 1 to 5 do (
			local fl = dotNetObject "System.Windows.Forms.FlowLayoutPanel"
			fl.FlowDirection = (dotNetClass "System.Windows.Forms.FlowDirection").TopDown
			fl.WrapContents = false
			fl.AutoScroll = true
			fl.BackColor = dc cBg
			fl.Padding = dotNetObject "System.Windows.Forms.Padding" 12 6 12 6
			fl.Dock = Dock.Fill
			fl.Visible = false
			dotNet.setLifetimeControl fl #dotnet
			content.Controls.Add fl
			flows[k] = fl
		)
		-- порядок: заполняющая последней, верхние - снизу вверх
		root.Controls.Add content
		root.Controls.Add foot
		root.Controls.Add tabBar
		root.Controls.Add outRow
		root.Controls.Add head
		content.BringToFront()
		buildTabs()
		ready = true
		collectCams()
		markAll()
		layoutTabs()
		buildOutRow()
		showView()
	),

	fn shutdown = (
		ready = false
		root = undefined
		content = undefined
		planBox = undefined
		flow = undefined
		flows = #(undefined, undefined, undefined, undefined, undefined)
		held = #(#(), #(), #(), #(), #(), #())
		tabBtns = #()
		tabPanel = undefined
		viewNow = 0
		footKey = 0
		headKey = -1
	),

	fn open = (
		try (destroyDialog CB_dlg) catch ()
		loadPrefs()
		if sortOnOpen do (try (g.sortBatchRenderQueue()) catch ())
		g.refreshTechGeneratorUI()
		g.refreshPreviewListUI()
		createDialog CB_dlg 460 860 style:#(#style_titlebar, #style_border, #style_sysmenu, #style_resizing, #style_minimizebox)
	)
)

/* ---------- обработчики .NET (глобальные функции) ---------- */

fn CB_onClick sender e = (if CB_UI != undefined do CB_UI.act (sender.Tag as string))

-- двойной клик по строке камеры - в вид камеры
fn CB_onDbl sender e = (
	local t = sender.Tag as string
	if CB_UI != undefined and (matchPattern t pattern:"cam.sel|*") do CB_UI.act (substituteString t "cam.sel" "cam.jump")
)

fn CB_applyField tb = (if CB_UI != undefined do CB_UI.setField (tb.Tag as string) (tb.Text as string))

fn CB_onFieldKey sender e = (
	if e.KeyValue == 13 do (
		e.SuppressKeyPress = true
		CB_applyField sender
	)
)
fn CB_onFieldLeave sender e = (CB_applyField sender)

-- пока курсор в поле, горячие клавиши Max не перехватывают ввод
fn CB_onFocusIn sender e = (enableAccelerators = false)
fn CB_onFocusOut sender e = (enableAccelerators = true)

rollout CB_dlg "CAMERA BATCH" width:460 height:860
(
	dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:460 height:860

	on CB_dlg open do (
		try (CB_UI.build rootCtl)
		catch (messageBox ("CAMERA BATCH не смог построить окно:\n" + (getCurrentException())) title:"CAMERA BATCH")
	)
	on CB_dlg resized s do (
		rootCtl.width = s.x
		rootCtl.height = s.y
		try (CB_UI.onResize()) catch ()
	)
	on CB_dlg close do (try (CB_UI.shutdown()) catch ())
)


fn fn_CoronaAutoTechCamWatch =
(
    if g_CoronaAutoTechMgr == undefined or not g_CoronaAutoTechMgr.autoCamRes do return()
    local curCam = viewport.getCamera()
    if curCam != g_CoronaAutoTechMgr.lastActiveCam do
    (
        g_CoronaAutoTechMgr.lastActiveCam = curCam
        if isValidNode curCam do
        (
            g_CoronaAutoTechMgr.syncViewportToCameraResolution curCam fromRedraw:true
        )
    )
)

g_CoronaAutoTechMgr = CoronaAutoTechController()
g_CoronaAutoTechMgr.scriptSourcePath = getSourceFileName()
-- логотип: icon.png рядом со скриптом (папка скрипта в CreativeLaunch)
(
    local ownIcon = (getFilenamePath g_CoronaAutoTechMgr.scriptSourcePath) + "icon.png"
    if doesFileExist ownIcon do g_CoronaAutoTechMgr.logoPath = ownIcon
)
g_CoronaAutoTechMgr.loadFromScene()
-- переносимость: если пресета .conf нет по сохранённому пути (другой компьютер),
-- берём первый .conf из папки presets рядом со скриптом
if not (doesFileExist g_CoronaAutoTechMgr.presetConfPath) do
(
    local confs = getFiles ((getFilenamePath g_CoronaAutoTechMgr.scriptSourcePath) + "presets\\*.conf")
    if confs.count > 0 do g_CoronaAutoTechMgr.presetConfPath = confs[1]
)
CB_UI = CBUI g:g_CoronaAutoTechMgr
g_CoronaAutoTechMgr.showUI()

registerRedrawViewsCallback fn_CoronaAutoTechCamWatch
callbacks.addScript #viewportChange "fn_CoronaAutoTechCamWatch()" id:#CoronaAutoTechCamResSync
if (viewport.getCamera() != undefined) do g_CoronaAutoTechMgr.syncViewportToCameraResolution (viewport.getCamera()) fromRedraw:false
