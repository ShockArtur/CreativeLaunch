/*
MARBLE TILES - мраморная плитка                          v2.7
3ds Max 2022-2027. Движок: scripts\_common\LAYOUT_CORE.ms

Окно в стиле CreativeLaunch: тёплая тёмная тема, карточки, поля ввода, переключатели.
Логика прежняя - живой пол, раскладки, превью, материал.

Живой пол:
  1. Выдели пол или стену (объект, полигоны Editable Poly или замкнутый сплайн) и нажми
     «Назначить пол / стену». На стене ряды идут горизонтально, плитка растёт в сторону комнаты.
     У стены-коробки берётся сторона, которая смотрит на тебя во вьюпорте; «Другая сторона» - развернуть.
     Плитка сразу строится.
  2. Меняй параметры: при включённом «Обновлять сразу» пол в сцене перестраивается сам.
  3. Настройки хранятся в объекте плитки. Выдели его - окно подтянет все параметры.
     Имя, материал, слой и модификаторы сверху при перестройке сохраняются.

Мельница - прямоугольники вокруг квадратной вставки. «Вставка» задаёт размер маленькой
плитки, ширина прямоугольников подстраивается сама (ширина = длина - вставка).
2 квадрата - большие квадраты (Длина) и маленькие (Вставка) лесенкой.
Октагон - квадраты (Длина) со срезанными углами и ромбы-вставки (сторона = Вставка).
Вставке отдельный ID - вставка получает Material ID = вариации + 1 (например, чёрный мрамор).
Случайный размер - каждая плитка получает размер между «от» и «до» (только прямая).
Разбежка - сдвиг каждого следующего ряда: 0% ровная сетка, 50% - с половиной соседней, 33% - с трети.
Шов, фаска, толщина - в мм. Затирка - под плиткой отдельный объект шва.
Вариации (ID) - плиткам случайно раздаются Material ID 1..N (для Multi/Sub или Corona Multimap).
Случайный UV - текстура сдвигается на каждой плитке, чтобы мрамор не повторялся.
*/

global MT_dlg, LAYOUT_CORE, MT_UI

-- обработчики окна объявляем глобальными: лаунчер грузит скрипт через fileIn из функции,
-- иначе они остаются локальными и dotNet.addEventHandler получает undefined
global MTH_onAssign, MTH_onGo, MTH_onToggle, MTH_onLay, MTH_onPreset, MTH_onStag, MTH_onHelp
global MTH_onField, MTH_onFieldKey, MTH_onFocusIn, MTH_onFocusOut

-- функции движка используются методами структуры: объявляем глобальными до загрузки LAYOUT_CORE
global CL_hold, CL_slotOf, CL_font, CL_text, CL_textSize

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

struct MTUI
(
	dir = "",
	version = "2.9",
	root = undefined, prev = undefined,

	-- состояние
	cur = 1,
	ready = false,
	busy = false,
	curNode = undefined,
	curLoops = #(),
	curFloor = "",
	lastErr = "",

	-- значения полей, пределы и сами контролы
	nums = undefined,
	lims = undefined,
	tbs = undefined,
	fbox = undefined,
	tgs = undefined,
	ddPreset = undefined,
	lbState = undefined, stDot = undefined, lbHint = undefined, lbFloor = undefined,
	views = #(),
	stagBtns = #(),
	keysOrder = #(),

	-- раскладки
	layouts = #(#straight, #diagonal, #herring, #pinwheel, #pythagor, #octagon),
	names = #("Прямая", "Диагональ", "Ёлочка", "Мельница", "2 квадрата", "Октагон"),
	thumbs = #([600, 600], [600, 600], [600, 150], [600, 300], [600, 300], [600, 300]),
	presets = #("600×600", "600×1200", "800×800", "1200×1200", "300×600", "750×1500", "1200×2400"),
	presetVals = #([600, 600], [600, 1200], [800, 800], [1200, 1200], [300, 600], [750, 1500], [1200, 2400]),
	seamCol = color 70 70 74,
	baseCol = color 212 210 204,

	-- цвета, как у CreativeLaunch
	cBg = color 36 31 27, cPanel = color 44 38 33, cCard = color 54 46 40,
	cInput = color 28 24 21, cText = color 238 228 214, cSub = color 168 152 136,
	cAccent = color 224 138 74, cAccentText = color 30 22 16, cLine = color 74 63 54,
	cOk = color 130 196 112, cErr = color 226 92 80,

	fn dc c = ((dotNetClass "System.Drawing.Color").FromArgb 255 (c.r as integer) (c.g as integer) (c.b as integer)),
	fn pt x y = (dotNetObject "System.Drawing.Point" (x as integer) (y as integer)),
	fn sz w h = (dotNetObject "System.Drawing.Size" (w as integer) (h as integer)),
	fn place ctl x y w h = (ctl.Location = pt x y; ctl.Size = sz (amax 1 w) (amax 1 h)),
	fn hand = ((dotNetClass "System.Windows.Forms.Cursors").Hand),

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
		ctl.Region = CL_hold (dotNetObject "System.Drawing.Region" gp) slot:("rgn" + (CL_slotOf ctl))
		gp.Dispose()
	),

	fn mkPanel parent bc = (
		local p = dotNetObject "System.Windows.Forms.Panel"
		p.BackColor = dc bc
		if parent != undefined do parent.Controls.Add p
		p
	),

	fn mkLabel parent txt fsz fore bold:false align:#left = (
		local l = dotNetObject "System.Windows.Forms.Label"
		l.UseCompatibleTextRendering = false
		l.AutoSize = false
		l.AutoEllipsis = false
		l.Text = txt
		l.Font = CL_font fsz bold:bold
		l.ForeColor = dc fore
		l.BackColor = (dotNetClass "System.Drawing.Color").Transparent
		local CA = dotNetClass "System.Drawing.ContentAlignment"
		l.TextAlign = if align == #center then CA.MiddleCenter else if align == #right then CA.MiddleRight else CA.MiddleLeft
		if parent != undefined do parent.Controls.Add l
		l
	),

	fn mkButton parent txt bc fore bold:false fsz:9.5 = (
		local b = mkLabel parent txt fsz fore bold:bold align:#center
		b.BackColor = dc bc
		b.Cursor = hand()
		b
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

	/* ---------- значения полей ---------- */

	fn numFmt v = (if (abs (v - (floor (v + 0.5)))) < 0.001 then ((floor (v + 0.5)) as string) else (formattedPrint v format:".1f")),
	fn nv key = (GetDictValue nums key),
	fn setNum key v = (
		local lim = GetDictValue lims key
		v = amax lim[1] (amin lim[2] v)
		if lim[3] do v = floor (v + 0.5)
		PutDictValue nums key v
		v
	),
	fn syncFields = (
		for key in keysOrder do (
			if (HasDictValue tbs key) do (
				local tb = GetDictValue tbs key
				if tb != undefined and tb.Focused == false do tb.Text = numFmt (nv key)
			)
		)
	),
	-- кнопки-надписи не забирают фокус: перед любым действием забираем то,
	-- что пользователь набрал в полях, иначе в построение уйдут старые значения
	fn commitAll = (
		for key in keysOrder do (
			if (HasDictValue tbs key) do (
				local tb = GetDictValue tbs key
				local v = (substituteString (tb.Text as string) "," ".") as float
				if v == undefined do tb.Text = numFmt (nv key)
				if v != undefined do (
					setNum key v
					tb.Text = numFmt (nv key)
				)
			)
		)
	),
	fn fEnabled key isOn = (
		if (HasDictValue tbs key) do (GetDictValue tbs key).Enabled = isOn
		if (HasDictValue fbox key) do (
			local bx = GetDictValue fbox key
			bx.BackColor = dc (if isOn then cInput else cPanel)
		)
	),

	/* ---------- переключатели ---------- */

	fn tgGet key = ((GetDictValue tgs key)[3]),
	fn setTg key isOn = (
		if not (HasDictValue tgs key) do return undefined
		local t = GetDictValue tgs key
		local p = t[1]
		local l = t[2]
		p.BackColor = dc (if isOn then cAccent else cCard)
		l.ForeColor = dc (if isOn then cAccentText else cText)
		l.Font = CL_font 8.5 bold:isOn
		PutDictValue tgs key #(p, l, isOn)
	),
	fn mkToggle parent key cap x y w h isOn = (
		local p = mkPanel parent (if isOn then cAccent else cCard)
		place p x y w h
		roundIt p 8
		local l = mkLabel p cap 8.5 (if isOn then cAccentText else cText) bold:isOn align:#center
		place l 4 0 (w - 8) h
		p.Tag = key
		l.Tag = key
		p.Cursor = hand()
		l.Cursor = hand()
		dotNet.addEventHandler p "Click" MTH_onToggle
		dotNet.addEventHandler l "Click" MTH_onToggle
		dotNet.setLifetimeControl p #dotnet
		dotNet.setLifetimeControl l #dotnet
		PutDictValue tgs key #(p, l, isOn)
		p
	),

	/* ---------- поля ввода ---------- */

	fn mkField parent key cap x y w = (
		local l = mkLabel parent cap 9 cSub
		place l x y (w - 68) 28
		local bx = mkPanel parent cInput
		place bx (x + w - 60) (y + 2) 60 24
		roundIt bx 6
		local tb = dotNetObject "System.Windows.Forms.TextBox"
		tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
		tb.TextAlign = (dotNetClass "System.Windows.Forms.HorizontalAlignment").Center
		tb.Font = CL_font 9.5 bold:true
		tb.BackColor = dc cInput
		tb.ForeColor = dc cText
		tb.Text = numFmt (nv key)
		tb.Tag = key
		place tb 3 3 54 18
		bx.Controls.Add tb
		dotNet.addEventHandler tb "KeyDown" MTH_onFieldKey
		dotNet.addEventHandler tb "Leave" MTH_onField
		dotNet.addEventHandler tb "GotFocus" MTH_onFocusIn
		dotNet.addEventHandler tb "LostFocus" MTH_onFocusOut
		dotNet.setLifetimeControl tb #dotnet
		PutDictValue tbs key tb
		PutDictValue fbox key bx
		append keysOrder key
		tb
	),
	fn applyField tb = (
		local key = tb.Tag as string
		local v = (substituteString (tb.Text as string) "," ".") as float
		if v == undefined do tb.Text = numFmt (nv key)
		if v != undefined do (
			setNum key v
			tb.Text = numFmt (nv key)
			refresh()
			liveBuild()
		)
	),

	/* ---------- конфигурация ---------- */

	fn makeCfg lay = (
		LayoutCfg kind:"TILES" layout:lay \
			L:(nv "L") W:(nv "W") rnd:(tgGet "rnd") Lmax:(nv "Lmax") Wmax:(nv "Wmax") \
			T:(nv "T") gap:(nv "gap") chamfer:(nv "ch") stagger:((nv "stag") / 100.0) \
			rot:(nv "rot") offX:(nv "x") offY:(nv "y") ins:(nv "ins") insID:(tgGet "insID") \
			smart:(tgGet "smart") ids:((nv "ids") as integer) tex:(nv "tex") \
			randUV:(tgGet "uv") grout:(tgGet "grout") groutDepth:(nv "gd")
	),
	fn applyCfg c = (
		cur = findItem layouts c.layout
		if cur == 0 do cur = 1
		setNum "L" c.L; setNum "W" c.W; setTg "rnd" c.rnd; setNum "ins" c.ins; setTg "insID" c.insID
		setNum "Lmax" c.Lmax; setNum "Wmax" c.Wmax
		setNum "T" c.T; setNum "gap" c.gap; setNum "ch" c.chamfer
		setNum "stag" (c.stagger * 100.0); setNum "rot" c.rot; setNum "x" c.offX; setNum "y" c.offY
		setTg "smart" c.smart; setTg "grout" c.grout; setNum "gd" c.groutDepth
		setNum "ids" c.ids; setNum "tex" c.tex; setTg "uv" c.randUV
		syncFields()
	),
	fn capText = (
		local s = (numFmt (nv "L")) + " × " + (numFmt (nv "W"))
		if (tgGet "rnd") do s = (numFmt (nv "L")) + "-" + (numFmt (nv "Lmax")) + " × " + (numFmt (nv "W")) + "-" + (numFmt (nv "Wmax"))
		if (layouts[cur] == #pythagor or layouts[cur] == #octagon) do s = (numFmt (nv "L")) + " + " + (numFmt (nv "ins"))
		s + " мм · шов " + (numFmt (nv "gap"))
	),

	/* ---------- отрисовка ---------- */

	fn drawThumbs = (
		for i = 1 to views.count do (
			local c = LayoutCfg layout:layouts[i] L:thumbs[i].x W:thumbs[i].y ins:(if layouts[i] == #octagon then 200.0 else 300.0) \
				insID:(layouts[i] == #octagon) gap:12.0
			LAYOUT_CORE.styleThumb views[i] names[i] (i == cur)
			LAYOUT_CORE.setImage views[i] (LAYOUT_CORE.drawPreview c 70 38 3.2 seamCol baseCol "")
		)
	),

	fn refresh = (
		if not ready or LAYOUT_CORE == undefined do return undefined
		commitAll()
		local lay = layouts[cur]
		local rows = (lay == #straight or lay == #diagonal)
		local rndOn = tgGet "rnd"
		if lay != #straight do (rndOn = false; setTg "rnd" false)
		fEnabled "Lmax" rndOn
		fEnabled "Wmax" rndOn
		local stagOn = rows and (not rndOn)
		fEnabled "stag" stagOn
		for bt in stagBtns do bt.Enabled = stagOn
		fEnabled "gd" (tgGet "grout")
		local insLay = (lay == #pinwheel or lay == #pythagor or lay == #octagon)
		fEnabled "ins" insLay
		fEnabled "W" (lay != #pythagor and lay != #octagon)
		if lay == #pinwheel do setNum "ins" (amax 1.0 ((nv "L") - (nv "W")))
		for i = 1 to views.count do LAYOUT_CORE.styleThumb views[i] names[i] (i == cur)
		syncFields()
		if prev != undefined then (
			try (
				LAYOUT_CORE.setImage prev (LAYOUT_CORE.drawPreview (makeCfg lay) 472 128 8.0 seamCol baseCol (capText()))
				local hint = "Движок LAYOUT_CORE " + LAYOUT_CORE.version
				if LAYOUT_CORE.previewErr != "" do hint = "Превью: " + LAYOUT_CORE.previewErr
				if LAYOUT_CORE.previewErr == "" and lay == #pinwheel and (nv "W") >= (nv "L") * 0.98 do hint = "Мельница: задай «Вставку», иначе выйдет сетка"
				if LAYOUT_CORE.previewErr == "" and lay == #pythagor and (nv "ins") >= (nv "L") * 0.98 do hint = "2 квадрата: вставка должна быть меньше длины"
				if LAYOUT_CORE.previewErr == "" and lay == #octagon and (nv "ins") >= (nv "L") * 0.69 do hint = "Октагон: вставка слишком большая для плитки"
				lbHint.Text = hint
			)
			catch (lbHint.Text = "Превью: " + (getCurrentException()))
		)
	),

	fn setState txt kind:#idle = (
		if lbState == undefined do return undefined
		lbState.Text = txt
		if stDot != undefined do stDot.BackColor = dc (if kind == #ok then cOk else if kind == #err then cErr else cSub)
	),

	fn showFloor = (
		if lbFloor == undefined do return undefined
		local s = "Поверхность не назначена"
		if curLoops.count > 0 do s = "Пол: " + curFloor + " (результат удалён)"
		if isValidNode curNode do s = "Пол: " + curFloor + "  >  " + curNode.name
		lbFloor.Text = s
	),

	fn reportErr loud = (
		setState "Не получилось, текст в буфере обмена" kind:#err
		try (setClipboardText LAYOUT_CORE.lastErr) catch ()
		if loud do messageBox LAYOUT_CORE.lastErr title:"MARBLE TILES"
	),

	/* ---------- построение ---------- */

	fn build loud = (
		if busy or curLoops.count == 0 do return undefined
		busy = true
		setState "Строю..."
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
			setState ("Готово за " + (((timeStamp() - t0) / 1000.0) as string) + " с") kind:#ok
			if loud and LAYOUT_CORE.notes.count > 0 do (
				local tx = ""
				for n in LAYOUT_CORE.notes do tx += n + "\n"
				messageBox tx title:"MARBLE TILES"
			)
		)
		showFloor()
		redrawViews()
	),

	fn liveBuild = (if ready and (tgGet "live") and (isValidNode curNode) do build false),

	fn loadFrom node = (
		local m = LAYOUT_CORE.readMeta node
		curNode = node
		curLoops = m[2]
		curFloor = m[3]
		setTg "flip" false
		applyCfg m[1]
		refresh()
		showFloor()
		setState ("Настройки взяты из " + node.name) kind:#ok
	),

	fn onSel = (
		if not ready or busy do return undefined
		local sel = selection as array
		if sel.count == 1 and sel[1] != curNode and (LAYOUT_CORE.isResult sel[1] "TILES") do loadFrom sel[1]
	),

	fn assign = (
		local sel = selection as array
		if sel.count == 1 and (LAYOUT_CORE.isResult sel[1] "TILES") do (loadFrom sel[1]; return undefined)
		local loops = #()
		try (loops = LAYOUT_CORE.floorLoops sel flip:(tgGet "flip")) catch (LAYOUT_CORE.lastErr = getCurrentException())
		if loops.count == 0 do (
			messageBox ("Выдели пол или стену: объект, полигоны Editable Poly или замкнутый сплайн.\n" + LAYOUT_CORE.lastErr) title:"MARBLE TILES"
			return undefined
		)
		curLoops = loops
		curFloor = ""
		for o in sel do curFloor += (if curFloor == "" then "" else ", ") + o.name
		curNode = undefined
		build true
		if isValidNode curNode do select curNode
	),

	fn setLay i = (
		cur = i
		if layouts[i] == #pinwheel and (nv "W") >= (nv "L") * 0.98 do setNum "W" ((nv "L") * 0.5)
		if layouts[i] == #pythagor and (nv "ins") >= (nv "L") * 0.98 do setNum "ins" ((nv "L") * 0.5)
		if layouts[i] == #octagon and (nv "ins") >= (nv "L") * 0.69 do setNum "ins" ((nv "L") * 0.25)
		if layouts[i] == #octagon do setTg "insID" true
		refresh()
		liveBuild()
	),

	fn stepStag pct = (setNum "stag" pct; refresh(); liveBuild()),

	fn setPreset i = (
		if i < 1 or i > presetVals.count do return undefined
		setNum "L" presetVals[i].x
		setNum "W" presetVals[i].y
		syncFields()
		refresh()
		liveBuild()
	),

	fn doToggle key = (
		if key == "rnd" and layouts[cur] != #straight do return undefined
		local isOn = not (tgGet key)
		setTg key isOn
		if key == "flip" and curLoops.count > 0 do curLoops = LAYOUT_CORE.flipLoops curLoops
		refresh()
		if key == "live" then (if isOn do liveBuild())
		else liveBuild()
	),

	/* ---------- сборка окна ---------- */

	fn setupData = (
		nums = Dictionary #string
		lims = Dictionary #string
		tbs = Dictionary #string
		fbox = Dictionary #string
		tgs = Dictionary #string
		keysOrder = #()

		PutDictValue nums "L" 600.0
		PutDictValue nums "W" 600.0
		PutDictValue nums "ins" 300.0
		PutDictValue nums "Lmax" 600.0
		PutDictValue nums "Wmax" 600.0
		PutDictValue nums "T" 12.0
		PutDictValue nums "gap" 2.0
		PutDictValue nums "ch" 1.0
		PutDictValue nums "stag" 0.0
		PutDictValue nums "rot" 0.0
		PutDictValue nums "x" 0.0
		PutDictValue nums "y" 0.0
		PutDictValue nums "gd" 1.0
		PutDictValue nums "ids" 1.0
		PutDictValue nums "tex" 1000.0

		PutDictValue lims "L" #(10.0, 5000.0, false)
		PutDictValue lims "W" #(10.0, 5000.0, false)
		PutDictValue lims "ins" #(1.0, 5000.0, false)
		PutDictValue lims "Lmax" #(10.0, 5000.0, false)
		PutDictValue lims "Wmax" #(10.0, 5000.0, false)
		PutDictValue lims "T" #(1.0, 100.0, false)
		PutDictValue lims "gap" #(0.0, 20.0, false)
		PutDictValue lims "ch" #(0.0, 20.0, false)
		PutDictValue lims "stag" #(0.0, 100.0, false)
		PutDictValue lims "rot" #(-360.0, 360.0, false)
		PutDictValue lims "x" #(-10000.0, 10000.0, false)
		PutDictValue lims "y" #(-10000.0, 10000.0, false)
		PutDictValue lims "gd" #(0.1, 50.0, false)
		PutDictValue lims "ids" #(1.0, 50.0, true)
		PutDictValue lims "tex" #(10.0, 20000.0, false)
		undefined
	),

	fn buildWin rootCtl = (
		setupData()
		root = mkPanel rootCtl cBg
		place root 0 0 520 830

		-- шапка (в стиле CreativeLaunch / MOLDING)
		local ic = dotNetObject "System.Windows.Forms.PictureBox"
		place ic 14 10 34 34
		ic.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
		local im = loadImg (dir + "icon.png")
		if im != undefined do ic.Image = im
		root.Controls.Add ic
		roundIt ic 8
		local ttl = mkLabel root "MARBLE TILES" 12.0 cText bold:true
		place ttl 56 8 320 22
		local sub = mkLabel root ("мраморная плитка · раскладки · v" + version) 8.5 cSub
		place sub 56 28 380 16
		local btnHelp = mkButton root "?" cCard cText bold:true fsz:10.0
		place btnHelp 478 12 28 28
		roundIt btnHelp 0
		dotNet.addEventHandler btnHelp "Click" MTH_onHelp
		dotNet.setLifetimeControl btnHelp #dotnet

		-- превью
		local cardPrev = mkPanel root cCard
		place cardPrev 12 48 496 150
		roundIt cardPrev 10
		prev = dotNetObject "System.Windows.Forms.PictureBox"
		place prev 12 11 472 128
		prev.BackColor = dc seamCol
		cardPrev.Controls.Add prev
		lbHint = mkLabel root "" 8.5 cSub
		place lbHint 14 204 492 16

		-- поверхность
		local cardSurf = mkPanel root cPanel
		place cardSurf 12 226 496 92
		roundIt cardSurf 10
		lbFloor = mkLabel cardSurf "Поверхность не назначена" 9 cText
		place lbFloor 12 8 472 18
		local btnAssign = mkButton cardSurf "Назначить пол / стену" cCard cText bold:true fsz:9.5
		place btnAssign 12 32 200 30
		roundIt btnAssign 9
		dotNet.addEventHandler btnAssign "Click" MTH_onAssign
		dotNet.setLifetimeControl btnAssign #dotnet
		mkToggle cardSurf "live" "Обновлять сразу" 210 32 140 30 true
		mkToggle cardSurf "flip" "Другая сторона" 356 32 128 30 false

		-- раскладка
		local cardLay = mkPanel root cPanel
		place cardLay 12 330 496 104
		roundIt cardLay 10
		local capLay = mkLabel cardLay "Раскладка" 9 cSub
		place capLay 12 4 200 16
		views = #()
		for i = 1 to 6 do (
			local b = dotNetObject "System.Windows.Forms.Button"
			b.Tag = i as string
			b.FlatStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
			b.FlatAppearance.BorderSize = 0
			b.Cursor = hand()
			place b (12 + (i - 1) * 80) 24 74 70
			roundIt b 8
			cardLay.Controls.Add b
			dotNet.addEventHandler b "Click" MTH_onLay
			dotNet.setLifetimeControl b #dotnet
			append views b
		)

		-- размер и укладка
		local cardPar = mkPanel root cPanel
		place cardPar 12 446 496 300
		roundIt cardPar 10
		local capPar = mkLabel cardPar "Размер и укладка" 9 cSub
		place capPar 12 4 200 16

		-- пресет
		ddPreset = dotNetObject "System.Windows.Forms.ComboBox"
		ddPreset.DropDownStyle = (dotNetClass "System.Windows.Forms.ComboBoxStyle").DropDownList
		ddPreset.FlatStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
		ddPreset.BackColor = dc cInput
		ddPreset.ForeColor = dc cText
		ddPreset.Font = CL_font 8.5
		for pnm in presets do ddPreset.Items.Add pnm
		ddPreset.SelectedIndex = 0
		place ddPreset 300 1 184 24
		cardPar.Controls.Add ddPreset
		dotNet.addEventHandler ddPreset "SelectedIndexChanged" MTH_onPreset
		dotNet.setLifetimeControl ddPreset #dotnet

		-- колонка A
		mkField cardPar "L" "Длина, мм" 12 28 176
		mkField cardPar "W" "Ширина, мм" 12 58 176
		mkField cardPar "ins" "Вставка, мм" 12 88 176
		mkField cardPar "T" "Толщина, мм" 12 118 176
		mkField cardPar "gap" "Шов, мм" 12 148 176
		mkField cardPar "ch" "Фаска, мм" 12 178 176

		-- колонка B
		mkField cardPar "stag" "Разбежка, %" 200 28 176
		local b0 = mkButton cardPar "0%" cCard cSub fsz:8
		place b0 200 58 40 22
		roundIt b0 6
		b0.Tag = "0"
		dotNet.addEventHandler b0 "Click" MTH_onStag
		dotNet.setLifetimeControl b0 #dotnet
		local b4 = mkButton cardPar "1/4" cCard cSub fsz:8
		place b4 244 58 40 22
		roundIt b4 6
		b4.Tag = "25"
		dotNet.addEventHandler b4 "Click" MTH_onStag
		dotNet.setLifetimeControl b4 #dotnet
		local b3 = mkButton cardPar "1/3" cCard cSub fsz:8
		place b3 288 58 40 22
		roundIt b3 6
		b3.Tag = "33.3333"
		dotNet.addEventHandler b3 "Click" MTH_onStag
		dotNet.setLifetimeControl b3 #dotnet
		local b2 = mkButton cardPar "1/2" cCard cSub fsz:8
		place b2 332 58 44 22
		roundIt b2 6
		b2.Tag = "50"
		dotNet.addEventHandler b2 "Click" MTH_onStag
		dotNet.setLifetimeControl b2 #dotnet
		stagBtns = #(b0, b4, b3, b2)

		mkField cardPar "rot" "Поворот, °" 200 88 176
		mkField cardPar "x" "Сдвиг X, мм" 200 118 176
		mkField cardPar "y" "Сдвиг Y, мм" 200 148 176
		mkField cardPar "ids" "Вариации (ID)" 200 178 176
		mkField cardPar "tex" "Текстура, мм" 200 208 176
		mkField cardPar "gd" "Шов ниже, мм" 12 208 176

		-- переключатели
		mkToggle cardPar "rnd" "Случайный размер" 12 238 116 28 false
		mkToggle cardPar "insID" "ID вставки" 132 238 116 28 false
		mkToggle cardPar "smart" "Умный крой" 252 238 116 28 false
		mkToggle cardPar "grout" "Затирка" 372 238 112 28 false
		mkToggle cardPar "uv" "Случайный UV" 12 268 116 28 true

		-- нижняя панель
		local btnGo = mkButton root "ОБНОВИТЬ ПЛИТКУ" cAccent cAccentText bold:true fsz:10.5
		place btnGo 12 758 496 38
		roundIt btnGo 19
		dotNet.addEventHandler btnGo "Click" MTH_onGo
		dotNet.setLifetimeControl btnGo #dotnet

		stDot = mkPanel root cSub
		place stDot 14 812 8 8
		roundIt stDot 0
		lbState = mkLabel root "" 8.5 cSub
		place lbState 28 806 480 20
	),

	fn shutdown = (
		prev = undefined
		views = #()
		stagBtns = #()
	)
)

MT_UI = MTUI()
MT_UI.dir = getFilenamePath (getThisScriptFilename())

fn MTH_onAssign sender e = (MT_UI.assign())
fn MTH_onGo sender e = (if isValidNode MT_UI.curNode then MT_UI.build true else MT_UI.assign())
fn MTH_onHelp sender e = (
	messageBox (
		"MARBLE TILES v" + MT_UI.version + "\n\n" +
		"1. Выделите пол, стену (полигоны Editable Poly) или замкнутый сплайн и нажмите «Назначить пол / стену».\n" +
		"2. На стене ряды идут горизонтально; «Другая сторона» разворачивает направление.\n" +
		"3. Выберите одну из 6 раскладок (Прямая, Диагональ, Ёлочка, Мельница, 2 квадрата, Октагон) и пресет размера.\n" +
		"4. При включённом «Обновлять сразу» плитка перестраивается автоматически.\n" +
		"5. Выделите созданный объект плитки, чтобы подтянуть его настройки в окно."
	) title:"Справка — MARBLE TILES"
)
fn MTH_onToggle sender e = (MT_UI.doToggle (sender.Tag as string))
fn MTH_onLay sender e = (MT_UI.setLay ((sender.Tag as string) as integer))
fn MTH_onStag sender e = (MT_UI.stepStag ((sender.Tag as string) as float))
fn MTH_onPreset sender e = (MT_UI.setPreset (sender.SelectedIndex + 1))
fn MTH_onField sender e = (MT_UI.applyField sender)
fn MTH_onFieldKey sender e = (
	if e.KeyValue == 13 do (
		e.SuppressKeyPress = true
		MT_UI.applyField sender
	)
)
fn MTH_onFocusIn sender e = (enableAccelerators = false)
fn MTH_onFocusOut sender e = (enableAccelerators = true)

rollout MT_dlg ("MARBLE TILES " + MT_UI.version) width:520 height:830
(
	dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:520 height:830

	on MT_dlg open do (
		if LAYOUT_CORE == undefined then (messageBox "Движок LAYOUT_CORE не загружен" title:"MARBLE TILES"; return undefined)
		local okBuild = true
		try (MT_UI.buildWin rootCtl) catch (okBuild = false; messageBox ("MARBLE TILES не смог построить окно:\n" + (getCurrentException())) title:"MARBLE TILES")
		MT_UI.ready = okBuild
		if okBuild do (
			try (MT_UI.drawThumbs()) catch (MT_UI.setState ("Значки: " + (getCurrentException())) kind:#err)
			MT_UI.refresh()
			MT_UI.showFloor()
			MT_UI.setState ("Движок LAYOUT_CORE " + LAYOUT_CORE.version)
			callbacks.removeScripts id:#MT_sel
			callbacks.addScript #selectionSetChanged "try (MT_UI.onSel()) catch ()" id:#MT_sel
			try (MT_UI.onSel()) catch ()
		)
	)
	on MT_dlg close do (
		callbacks.removeScripts id:#MT_sel
		for c in (#(MT_UI.prev) + MT_UI.views) do (try (LAYOUT_CORE.setImage c undefined) catch ())
		MT_UI.ready = false
		try (MT_UI.shutdown()) catch ()
	)
)

createDialog MT_dlg style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox)
