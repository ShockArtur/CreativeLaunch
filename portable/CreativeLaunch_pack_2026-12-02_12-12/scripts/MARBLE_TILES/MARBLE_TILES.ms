/*
MARBLE TILES - мраморная плитка                          v2.5
3ds Max 2022-2027. Движок: scripts\_common\LAYOUT_CORE.ms

Живой пол:
  1. Выдели пол или стену (объект, полигоны Editable Poly или замкнутый сплайн) и нажми
     «Назначить пол / стену». На стене ряды идут горизонтально, плитка растёт в сторону комнаты.
     У стены-коробки берётся сторона, которая смотрит на тебя во вьюпорте; «Другая сторона» - развернуть.
     Плитка сразу строится.
  2. Меняй параметры: при включённом «Обновлять сразу» пол в сцене перестраивается сам
     (ползунок - когда отпускаешь, превью меняется на ходу).
  3. Настройки хранятся в объекте плитки. Выдели его - окно подтянет все параметры.
     Имя, материал, слой и модификаторы сверху при перестройке сохраняются.

Мельница - прямоугольники вокруг квадратной вставки. «Вставка» задаёт размер маленькой
плитки, ширина прямоугольников подстраивается сама (ширина = длина - вставка).
2 квадрата - большие квадраты (Длина) и маленькие (Вставка) лесенкой.
Октагон - квадраты (Длина) со срезанными углами и ромбы-вставки (сторона = Вставка).
Вставке отдельный ID - вставка получает Material ID = вариации + 1 (например, чёрный мрамор).
Случайный размер - каждая плитка получает размер между «от» и «до» (только прямая).
Разбежка - сдвиг каждого следующего ряда: 0% ровная сетка, 50% - с половины соседней, 33% - с трети.
Шов, фаска, толщина - в мм. Затирка - под плиткой отдельный объект шва.
Вариации (ID) - плиткам случайно раздаются Material ID 1..N (для Multi/Sub или Corona Multimap).
Случайный UV - текстура сдвигается на каждой плитке, чтобы мрамор не повторялся.
*/

global MT_dlg, LAYOUT_CORE
try (destroyDialog MT_dlg) catch ()

(
	local dir = getFilenamePath (getThisScriptFilename())
	local found = false
	LAYOUT_CORE = undefined
	for p in #("..\\_common\\LAYOUT_CORE.ms", "..\\..\\_common\\LAYOUT_CORE.ms", "_common\\LAYOUT_CORE.ms") where not found do (
		local f = dir + p
		if doesFileExist f do (
			found = true
			try (fileIn f) catch (messageBox ("Движок раскладки не загрузился:\n" + (getCurrentException()) + "\n\nФайл: " + f) title:"MARBLE TILES")
		)
	)
	if not found do messageBox ("Не найден движок раскладки LAYOUT_CORE.ms в папке scripts\\_common рядом с " + dir) title:"MARBLE TILES"
)

rollout MT_dlg "MARBLE TILES 2.5" width:270
(
	local presets = #([600, 600], [600, 1200], [800, 800], [1200, 1200], [300, 600], [750, 1500], [1200, 2400])
	local layouts = #(#straight, #diagonal, #herring, #pinwheel, #pythagor, #octagon)
	local names = #("Прямая", "Диагональ", "Ёлочка", "Мельница", "2 квадрата", "Октагон")
	local thumbs = #([600, 600], [600, 600], [600, 150], [600, 300], [600, 300], [600, 300])
	local cur = 1
	local ready = false
	local busy = false
	local curNode = undefined
	local curLoops = #()
	local curFloor = ""
	local seamCol = color 70 70 74
	local baseCol = color 212 210 204

	dotNetControl pbPrev "System.Windows.Forms.PictureBox" width:246 height:120 align:#center
	label lbPrev "" align:#left
	group "Поверхность"
	(
		button btnAssign "Назначить пол / стену" width:246 height:30
		label lbFloor "Поверхность не назначена" align:#left
		checkbox chkLive "Обновлять сразу" checked:true across:2
		checkbox chkFlip "Другая сторона"
	)
	group "Раскладка"
	(
		dotNetControl bt1 "System.Windows.Forms.Button" width:78 height:62 across:3
		dotNetControl bt2 "System.Windows.Forms.Button" width:78 height:62
		dotNetControl bt3 "System.Windows.Forms.Button" width:78 height:62
		dotNetControl bt4 "System.Windows.Forms.Button" width:78 height:62 across:3
		dotNetControl bt5 "System.Windows.Forms.Button" width:78 height:62
		dotNetControl bt6 "System.Windows.Forms.Button" width:78 height:62
	)
	group "Размер"
	(
		dropdownlist ddPreset "Пресет" items:#("600×600", "600×1200", "800×800", "1200×1200", "300×600", "750×1500", "1200×2400") selection:1
		spinner spL "Длина, мм" range:[10, 5000, 600] type:#float fieldwidth:60 align:#right
		spinner spW "Ширина, мм" range:[10, 5000, 600] type:#float fieldwidth:60 align:#right
		spinner spIns "Вставка, мм" range:[1, 5000, 300] type:#float fieldwidth:60 align:#right enabled:false
		checkbox chkInsID "Вставке отдельный ID (вариации + 1)" enabled:false
		checkbox chkRnd "Случайный размер (от-до)"
		spinner spLmax "Длина до, мм" range:[10, 5000, 600] type:#float fieldwidth:60 align:#right enabled:false
		spinner spWmax "Ширина до, мм" range:[10, 5000, 600] type:#float fieldwidth:60 align:#right enabled:false
		spinner spT "Толщина, мм" range:[1, 100, 12] type:#float fieldwidth:60 align:#right
		spinner spGap "Шов, мм" range:[0, 20, 2] type:#float fieldwidth:60 align:#right
		spinner spCh "Фаска, мм" range:[0, 20, 1] type:#float fieldwidth:60 align:#right
	)
	group "Укладка"
	(
		spinner spStag "Разбежка, %" range:[0, 100, 0] type:#float fieldwidth:60 align:#right
		button b0 "0%" width:55 across:4
		button b4 "1/4" width:55
		button b3 "1/3" width:55
		button b2 "1/2" width:55
		spinner spRot "Поворот, °" range:[-360, 360, 0] type:#float fieldwidth:60 align:#right
		spinner spX "Сдвиг X, мм" range:[-10000, 10000, 0] type:#float fieldwidth:60 align:#right
		spinner spY "Сдвиг Y, мм" range:[-10000, 10000, 0] type:#float fieldwidth:60 align:#right
		checkbox chkSmart "Умный раскрой (без мелких обрезков)"
		checkbox chkGrout "Затирка (объект шва)"
		spinner spGD "Шов ниже плитки, мм" range:[0.1, 50, 1] type:#float fieldwidth:60 align:#right enabled:false
	)
	group "Материал"
	(
		spinner spIds "Вариации (ID)" range:[1, 50, 1] type:#integer fieldwidth:60 align:#right
		spinner spTex "Текстура, мм" range:[10, 20000, 1000] type:#float fieldwidth:60 align:#right
		checkbox chkUV "Случайный UV на каждом элементе" checked:true
	)
	button btnGo "ОБНОВИТЬ ПЛИТКА" width:246 height:36
	label lbState "" align:#left

	fn makeCfg lay = (
		LayoutCfg kind:"TILES" layout:lay \
			L:spL.value W:spW.value rnd:chkRnd.checked Lmax:spLmax.value Wmax:spWmax.value \
			T:spT.value gap:spGap.value chamfer:spCh.value stagger:(spStag.value / 100.0) \
			rot:spRot.value offX:spX.value offY:spY.value ins:spIns.value insID:chkInsID.checked smart:chkSmart.checked \
			ids:spIds.value tex:spTex.value randUV:chkUV.checked grout:chkGrout.checked groutDepth:spGD.value
	)

	fn applyCfg c = (
		cur = findItem layouts c.layout
		if cur == 0 do cur = 1
		spL.value = c.L; spW.value = c.W; chkRnd.checked = c.rnd; spIns.value = c.ins; chkInsID.checked = c.insID
		spLmax.value = c.Lmax; spWmax.value = c.Wmax
		spT.value = c.T; spGap.value = c.gap; spCh.value = c.chamfer
		spStag.value = c.stagger * 100.0; spRot.value = c.rot; spX.value = c.offX; spY.value = c.offY
		chkSmart.checked = c.smart; chkGrout.checked = c.grout; spGD.value = c.groutDepth
		spIds.value = c.ids; spTex.value = c.tex; chkUV.checked = c.randUV
	)

	fn fmt v = (if (v - (floor v)) < 0.001 then ((v as integer) as string) else (formattedPrint v format:".1f"))

	fn capText = (
		local sz = if chkRnd.checked then ((fmt spL.value) + "-" + (fmt spLmax.value) + " × " + (fmt spW.value) + "-" + (fmt spWmax.value))
			else if layouts[cur] == #pythagor or layouts[cur] == #octagon then ((fmt spL.value) + " + " + (fmt spIns.value))
			else ((fmt spL.value) + " × " + (fmt spW.value))
		sz + " мм · шов " + (fmt spGap.value)
	)

	fn drawThumbs = (
		local bts = #(bt1, bt2, bt3, bt4, bt5, bt6)
		for i = 1 to bts.count do (
			local c = LayoutCfg layout:layouts[i] L:thumbs[i].x W:thumbs[i].y ins:(if layouts[i] == #octagon then 200.0 else 300.0) insID:(layouts[i] == #octagon) gap:12.0
			LAYOUT_CORE.styleThumb bts[i] names[i] (i == cur)
			LAYOUT_CORE.setImage bts[i] (LAYOUT_CORE.drawPreview c 68 36 3.2 seamCol baseCol "")
		)
	)

	fn refresh = (
		if not ready or LAYOUT_CORE == undefined do return undefined
		local lay = layouts[cur]
		local rows = (lay == #straight or lay == #diagonal)
		chkRnd.enabled = (lay == #straight)
		if not chkRnd.enabled do chkRnd.checked = false
		spLmax.enabled = chkRnd.checked
		spWmax.enabled = chkRnd.checked
		for c in #(spStag, b0, b4, b3, b2) do c.enabled = rows and not chkRnd.checked
		spGD.enabled = chkGrout.checked
		local insLay = (lay == #pinwheel or lay == #pythagor or lay == #octagon)
		spIns.enabled = insLay
		chkInsID.enabled = insLay
		spW.enabled = (lay != #pythagor and lay != #octagon)
		if lay == #pinwheel do spIns.value = amax 1.0 (spL.value - spW.value)
		local bts = #(bt1, bt2, bt3, bt4, bt5, bt6)
		for i = 1 to bts.count do LAYOUT_CORE.styleThumb bts[i] names[i] (i == cur)
		local ok = true
		try (LAYOUT_CORE.setImage pbPrev (LAYOUT_CORE.drawPreview (makeCfg lay) 246 120 4.5 seamCol baseCol (capText())))
		catch (ok = false; lbPrev.text = "Превью: " + (getCurrentException()))
		if ok do lbPrev.text = if LAYOUT_CORE.previewErr != "" then ("Превью: " + LAYOUT_CORE.previewErr) else (if lay == #pinwheel and spW.value >= spL.value * 0.98 then "Мельница: задай «Вставку», иначе выйдет сетка" else if lay == #pythagor and spIns.value >= spL.value * 0.98 then "2 квадрата: вставка должна быть меньше длины" else if lay == #octagon and spIns.value >= spL.value * 0.69 then "Октагон: вставка слишком большая для плитки" else ("Движок LAYOUT_CORE " + LAYOUT_CORE.version))
	)

	fn showFloor = (
		lbFloor.text = if isValidNode curNode then ("Пол: " + curFloor + "  >  " + curNode.name)
			else if curLoops.count > 0 then ("Пол: " + curFloor + " (результат удалён)")
			else "Поверхность не назначена"
	)

	fn reportErr loud = (
		lbState.text = "Не получилось, текст в буфере обмена"
		try (setClipboardText LAYOUT_CORE.lastErr) catch ()
		if loud do messageBox LAYOUT_CORE.lastErr title:"MARBLE TILES"
	)

	-- построить (первый раз) или перестроить пол. loud - показывать окна с сообщениями
	fn build loud = (
		if busy or curLoops.count == 0 do return undefined
		busy = true
		lbState.text = "Строю..."
		local t0 = timeStamp()
		local node = undefined
		LAYOUT_CORE.lastErr = ""
		if not (isValidNode curNode) then (
			undo "MARBLE TILES" on (
				try (node = LAYOUT_CORE.live undefined curLoops (makeCfg layouts[cur]) curFloor)
				catch (LAYOUT_CORE.lastErr = "Ошибка MARBLE TILES: " + (getCurrentException()))
			)
		)
		else (
			undo off (
				try (node = LAYOUT_CORE.live curNode curLoops (makeCfg layouts[cur]) curFloor)
				catch (LAYOUT_CORE.lastErr = "Ошибка MARBLE TILES: " + (getCurrentException()))
			)
		)
		busy = false
		if node == undefined then reportErr loud
		else (
			curNode = node
			lbState.text = "Готово за " + (((timeStamp() - t0) / 1000.0) as string) + " с"
			if loud and LAYOUT_CORE.notes.count > 0 do (
				local tx = ""
				for n in LAYOUT_CORE.notes do tx += n + "\n"
				messageBox tx title:"MARBLE TILES"
			)
		)
		showFloor()
		redrawViews()
	)

	fn liveBuild = (if ready and chkLive.checked and (isValidNode curNode) do build false)

	-- взять настройки и контур из готового пола
	fn loadFrom node = (
		local m = LAYOUT_CORE.readMeta node
		curNode = node
		curLoops = m[2]
		curFloor = m[3]
		chkFlip.checked = false
		applyCfg m[1]
		refresh()
		showFloor()
		lbState.text = "Настройки взяты из " + node.name
	)

	fn onSel = (
		if not ready or busy do return undefined
		local s = selection as array
		if s.count == 1 and s[1] != curNode and (LAYOUT_CORE.isResult s[1] "TILES") do loadFrom s[1]
	)

	fn assign = (
		local s = selection as array
		if s.count == 1 and (LAYOUT_CORE.isResult s[1] "TILES") do (loadFrom s[1]; return undefined)
		local loops = #()
		try (loops = LAYOUT_CORE.floorLoops s flip:chkFlip.checked) catch (LAYOUT_CORE.lastErr = getCurrentException())
		if loops.count == 0 do (
			messageBox ("Выдели пол или стену: объект, полигоны Editable Poly или замкнутый сплайн.\n" + LAYOUT_CORE.lastErr) title:"MARBLE TILES"
			return undefined
		)
		curLoops = loops
		curFloor = ""
		for o in s do curFloor += (if curFloor == "" then "" else ", ") + o.name
		curNode = undefined
		build true
		if isValidNode curNode do select curNode
	)

	fn setLay i = (
		cur = i
		if layouts[i] == #pinwheel and spW.value >= spL.value * 0.98 do spW.value = spL.value * 0.5
		if layouts[i] == #pythagor and spIns.value >= spL.value * 0.98 do spIns.value = spL.value * 0.5
		if layouts[i] == #octagon and spIns.value >= spL.value * 0.69 do spIns.value = spL.value * 0.25
		if layouts[i] == #octagon do chkInsID.checked = true
		refresh()
		liveBuild()
	)

	on MT_dlg open do (
		if LAYOUT_CORE == undefined do (lbPrev.text = "Движок не загружен"; return undefined)
		pbPrev.BackColor = LAYOUT_CORE.dnColor seamCol
		lbPrev.text = "Движок LAYOUT_CORE " + LAYOUT_CORE.version
		ready = true
		try (drawThumbs()) catch (lbPrev.text = "Значки: " + (getCurrentException()))
		refresh()
		showFloor()
		callbacks.removeScripts id:#MT_sel
		callbacks.addScript #selectionSetChanged "try (MT_dlg.onSel()) catch ()" id:#MT_sel
		onSel()
	)
	on MT_dlg close do (
		callbacks.removeScripts id:#MT_sel
		for c in (#(pbPrev) + #(bt1, bt2, bt3, bt4, bt5, bt6)) do (try (LAYOUT_CORE.setImage c undefined) catch ())
	)

	on btnAssign pressed do assign()
	on btnGo pressed do (if isValidNode curNode then build true else assign())
	on chkLive changed v do (if v do liveBuild())
	on chkFlip changed v do (
		if curLoops.count > 0 do (
			curLoops = LAYOUT_CORE.flipLoops curLoops
			liveBuild()
		)
	)
	on bt1 click do setLay 1
	on bt2 click do setLay 2
	on bt3 click do setLay 3
	on bt4 click do setLay 4
	on bt5 click do setLay 5
	on bt6 click do setLay 6
	on ddPreset selected i do (spL.value = presets[i].x; spW.value = presets[i].y; refresh(); liveBuild())
	on b0 pressed do (spStag.value = 0; refresh(); liveBuild())
	on b4 pressed do (spStag.value = 25; refresh(); liveBuild())
	on b3 pressed do (spStag.value = 100.0 / 3.0; refresh(); liveBuild())
	on b2 pressed do (spStag.value = 50; refresh(); liveBuild())
	on spL changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spL buttonup do liveBuild()
	on spW changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spW buttonup do liveBuild()
	on spLmax changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spLmax buttonup do liveBuild()
	on spWmax changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spWmax buttonup do liveBuild()
	on spT changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spT buttonup do liveBuild()
	on spGap changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spGap buttonup do liveBuild()
	on spCh changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spCh buttonup do liveBuild()
	on spStag changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spStag buttonup do liveBuild()
	on spRot changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spRot buttonup do liveBuild()
	on spX changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spX buttonup do liveBuild()
	on spY changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spY buttonup do liveBuild()
	on spGD changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spGD buttonup do liveBuild()
	on spIds changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spIds buttonup do liveBuild()
	on spTex changed v inSpin do (refresh(); if not inSpin do liveBuild())
	on spTex buttonup do liveBuild()
	on chkRnd changed v do (refresh(); liveBuild())
	on chkSmart changed v do (refresh(); liveBuild())
	on chkGrout changed v do (refresh(); liveBuild())
	on chkUV changed v do (refresh(); liveBuild())
	on chkInsID changed v do (refresh(); liveBuild())
	on spIns changed v inSpin do (
		if layouts[cur] == #pinwheel do spW.value = amax 1.0 (spL.value - v)
		refresh()
		if not inSpin do liveBuild()
	)
	on spIns buttonup do liveBuild()
)

createDialog MT_dlg
