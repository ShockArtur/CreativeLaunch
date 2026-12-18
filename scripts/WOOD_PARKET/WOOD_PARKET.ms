/*
WOOD PARKET - паркетная доска                             v2.5
3ds Max 2022-2027. Движок: scripts\_common\LAYOUT_CORE.ms

Окно в стиле CreativeLaunch: тёплая тёмная тема, карточки, поля ввода, переключатели.
Логика прежняя - живой пол, 4 раскладки, превью, материал.

Живой пол:
  1. Выдели пол или стену (объект, полигоны Editable Poly или замкнутый сплайн) и нажми
     «Назначить пол / стену». На стене ряды идут горизонтально, паркет растёт в сторону комнаты.
     У стены-коробки берётся сторона, которая смотрит на тебя во вьюпорте; «Другая сторона» - развернуть.
  2. Меняй параметры: при включённом «Обновлять сразу» пол в сцене перестраивается сам.
  3. Настройки хранятся в объекте паркета. Выдели его - окно подтянет все параметры.
     Имя, материал, слой и модификаторы сверху при перестройке сохраняются.
*/

global WP_dlg, LAYOUT_CORE, WP_UI

global WPH_onAssign, WPH_onGo, WPH_onToggle, WPH_onLay, WPH_onPreset, WPH_onStag, WPH_onHelp
global WPH_onField, WPH_onFieldKey, WPH_onFocusIn, WPH_onFocusOut

global CL_hold, CL_slotOf, CL_font, CL_text, CL_textSize

try (destroyDialog WP_dlg) catch ()

(
	local dir = getFilenamePath (getThisScriptFilename())
	local found = false
	LAYOUT_CORE = undefined
	for p in #("..\\_common\\LAYOUT_CORE.ms", "..\\..\\_common\\LAYOUT_CORE.ms", "_common\\LAYOUT_CORE.ms") where not found do (
		local f = dir + p
		if doesFileExist f do (
			found = true
			try (fileIn f) catch (messageBox ("Движок раскладки не загрузился:\n" + (getCurrentException()) + "\n\nФайл: " + f) title:"WOOD PARKET")
		)
	)
	if not found do messageBox ("Не найден движок раскладки LAYOUT_CORE.ms в папке scripts\\_common рядом с " + dir) title:"WOOD PARKET"
)

struct WPUI
(
	dir = "",
	version = "2.7",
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
	layouts = #(#deck, #herring, #french, #squares),
	names = #("Палубная", "Ёлочка", "Франц. ёлочка", "Квадраты"),
	thumbs = #([1200, 180], [600, 90], [600, 100], [360, 90]),
	presets = #("1200×180", "1800×220", "2200×200", "600×90", "700×120", "500×70", "400×100"),
	presetVals = #([1200, 180], [1800, 220], [2200, 200], [600, 90], [700, 120], [500, 70], [400, 100]),
	seamCol = color 58 40 28,
	baseCol = color 190 138 92,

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
		) catch undefined
	),

	fn numVal k = (GetDictValue nums k),
	fn tgVal k = (GetDictValue tgs k),

	fn fmt v = (
		if (abs (v - (floor v))) < 0.001 then ((v as integer) as string)
		else (formattedPrint v format:".1f")
	),

	fn setNum k v = (
		local lm = GetDictValue lims k
		local val = amax lm[1] (amin lm[2] (v as float))
		if lm[3] == #int do val = (floor (val + 0.5)) as integer
		PutDictValue nums k val
		local tb = GetDictValue tbs k
		if tb != undefined do tb.Text = if lm[3] == #int then ((val as integer) as string) else (fmt val)
		val
	),

	fn setToggle k st = (
		PutDictValue tgs k st
		local p = GetDictValue fbox ("tg_" + k)
		if p != undefined do (
			local bx = p.Controls.Item[0]
			local lb = p.Controls.Item[1]
			bx.BackColor = dc (if st then cAccent else cInput)
			bx.Text = if st then "✓" else ""
			bx.ForeColor = dc cAccentText
			lb.ForeColor = dc (if st then cText else cSub)
		)
	),

	fn mkField parent k title x y w = (
		local p = mkPanel parent cPanel
		place p x y w 26
		local lb = mkLabel p title 8.5 cSub
		place lb 0 0 (w - 64) 26
		local wrap = mkPanel p cInput
		place wrap (w - 62) 2 62 22
		roundIt wrap 6
		local tb = dotNetObject "System.Windows.Forms.TextBox"
		tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
		tb.BackColor = dc cInput
		tb.ForeColor = dc cText
		tb.Font = CL_font 9.0
		tb.TextAlign = (dotNetClass "System.Windows.Forms.HorizontalAlignment").Right
		tb.Tag = k
		place tb 4 3 54 16
		wrap.Controls.Add tb
		dotNet.addEventHandler tb "LostFocus" WPH_onField
		dotNet.addEventHandler tb "KeyDown" WPH_onFieldKey
		dotNet.addEventHandler tb "Enter" WPH_onFocusIn
		dotNet.addEventHandler tb "GotFocus" WPH_onFocusIn
		dotNet.addEventHandler tb "MouseDown" WPH_onFocusIn
		dotNet.addEventHandler tb "Leave" WPH_onFocusOut
		dotNet.setLifetimeControl tb #dotnet
		PutDictValue tbs k tb
		PutDictValue fbox k p
		local lm = GetDictValue lims k
		local val = GetDictValue nums k
		tb.Text = if lm[3] == #int then ((val as integer) as string) else (fmt val)
		p
	),

	fn mkToggle parent k title x y w h init = (
		local p = mkPanel parent cPanel
		place p x y w h
		p.Cursor = hand()
		p.Tag = k
		local bx = mkLabel p (if init then "✓" else "") 9.0 cAccentText bold:true align:#center
		bx.BackColor = dc (if init then cAccent else cInput)
		place bx 0 ((h - 18) / 2) 18 18
		roundIt bx 5
		bx.Tag = k
		local lb = mkLabel p title 8.5 (if init then cText else cSub)
		place lb 24 0 (w - 24) h
		lb.Tag = k
		for c in #(p, bx, lb) do (
			dotNet.addEventHandler c "Click" WPH_onToggle
			dotNet.setLifetimeControl c #dotnet
		)
		PutDictValue tgs k init
		PutDictValue fbox ("tg_" + k) p
		p
	),

	fn setState txt kind:#idle = (
		if lbState == undefined do return undefined
		lbState.Text = txt
		local c = case kind of ( #ok: cOk; #err: cErr; default: cSub )
		lbState.ForeColor = dc c
		if stDot != undefined do stDot.BackColor = dc c
	),

	fn commitAll = (
		for k in keysOrder do (
			local tb = GetDictValue tbs k
			if tb != undefined do (
				local s = substituteString (tb.Text) "," "."
				local v = s as float
				if v != undefined then setNum k v
				else setNum k (numVal k)
			)
		)
	),

	fn setupData = (
		nums = Dictionary #string
		lims = Dictionary #string
		tbs = Dictionary #string
		fbox = Dictionary #string
		tgs = Dictionary #string
		keysOrder = #("L", "W", "Lmax", "minShift", "T", "gap", "ch", "stag", "ang", "rot", "x", "y", "fw", "ids", "tex")

		local defs = #(
			#("L", 1200.0, 10.0, 5000.0, #float),
			#("W", 180.0, 10.0, 5000.0, #float),
			#("Lmax", 1800.0, 10.0, 5000.0, #float),
			#("minShift", 150.0, 0.0, 3000.0, #float),
			#("T", 14.0, 1.0, 100.0, #float),
			#("gap", 0.5, 0.0, 20.0, #float),
			#("ch", 0.8, 0.0, 20.0, #float),
			#("stag", 33.3333, 0.0, 100.0, #float),
			#("ang", 45.0, 20.0, 70.0, #float),
			#("rot", 0.0, -360.0, 360.0, #float),
			#("x", 0.0, -10000.0, 10000.0, #float),
			#("y", 0.0, -10000.0, 10000.0, #float),
			#("fw", 0.0, 0.0, 500.0, #float),
			#("ids", 1, 1, 50, #int),
			#("tex", 1000.0, 10.0, 20000.0, #float)
		)
		for d in defs do (
			PutDictValue nums d[1] d[2]
			PutDictValue lims d[1] #(d[3], d[4], d[5])
		)
	),

	fn makeCfg lay = (
		LayoutCfg kind:"PARKET" layout:lay \
			L:(numVal "L") W:(numVal "W") rnd:(tgVal "rnd") Lmax:(numVal "Lmax") Wmax:(numVal "W") minShift:(numVal "minShift") \
			T:(numVal "T") gap:(numVal "gap") chamfer:(numVal "ch") stagger:((numVal "stag") / 100.0) \
			rot:(numVal "rot") offX:(numVal "x") offY:(numVal "y") fromWalls:(numVal "fw") ang:(numVal "ang") smart:(tgVal "smart") \
			ids:(numVal "ids") tex:(numVal "tex") randUV:(tgVal "uv") grout:false
	),

	fn applyCfg c = (
		cur = findItem layouts c.layout
		if cur == 0 do cur = 1
		setNum "L" c.L; setNum "W" c.W; setToggle "rnd" c.rnd
		setNum "Lmax" c.Lmax; setNum "minShift" c.minShift
		setNum "T" c.T; setNum "gap" c.gap; setNum "ch" c.chamfer
		setNum "stag" (c.stagger * 100.0); setNum "ang" c.ang; setNum "rot" c.rot
		setNum "x" c.offX; setNum "y" c.offY; setNum "fw" c.fromWalls
		setToggle "smart" c.smart; setNum "ids" c.ids; setNum "tex" c.tex; setToggle "uv" c.randUV
	),

	fn capText = (
		local sz = if (tgVal "rnd") then ((fmt (numVal "L")) + "-" + (fmt (numVal "Lmax")) + " × " + (fmt (numVal "W")))
			else ((fmt (numVal "L")) + " × " + (fmt (numVal "W")))
		names[cur] + " · " + sz + " мм · шов " + (fmt (numVal "gap"))
	),

	fn setFieldEnabled k en = (
		local tb = GetDictValue tbs k
		local p = GetDictValue fbox k
		if tb != undefined do tb.Enabled = en
		if p != undefined do p.Enabled = en
	),

	fn syncState = (
		local lay = layouts[cur]
		local isDeck = (lay == #deck)
		local isFr = (lay == #french)
		setFieldEnabled "stag" isDeck
		for b in stagBtns do b.Enabled = isDeck
		setFieldEnabled "ang" isFr
		local rndOn = isDeck and (tgVal "rnd")
		setFieldEnabled "Lmax" rndOn
		setFieldEnabled "minShift" rndOn
		local tgR = GetDictValue fbox "tg_rnd"
		if tgR != undefined do tgR.Enabled = isDeck
		if lbHint != undefined do lbHint.Text = capText()
	),

	fn draw = (
		if prev == undefined or LAYOUT_CORE == undefined do return undefined
		local pw = prev.Width, ph = prev.Height
		if pw < 10 or ph < 10 do return undefined
		LAYOUT_CORE.setImage prev (LAYOUT_CORE.drawPreview (makeCfg layouts[cur]) pw ph 8.0 seamCol baseCol (capText()))
		for i = 1 to 4 do (
			local b = views[i]
			local bg = if i == cur then cAccent else cCard
			local c = makeCfg layouts[i]
			c.L = thumbs[i].x; c.W = thumbs[i].y
			LAYOUT_CORE.setImage b (LAYOUT_CORE.drawPreview c (b.Width - 6) (b.Height - 20) 3.2 seamCol baseCol "")
			b.ImageAlign = (dotNetClass "System.Drawing.ContentAlignment").TopCenter
			b.Text = names[i]
			b.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").BottomCenter
			b.Font = CL_font 7.5 bold:(i == cur)
			b.ForeColor = dc (if i == cur then cAccentText else cText)
			b.BackColor = dc bg
		)
	),

	fn refresh = (
		commitAll()
		syncState()
		draw()
	),

	fn setFloorLabel = (
		if lbFloor == undefined do return undefined
		lbFloor.Text = if curFloor != "" then ("Поверхность: " + curFloor) else "Поверхность не назначена"
		lbFloor.ForeColor = dc (if curFloor != "" then cText else cSub)
	),

	fn build loud = (
		if LAYOUT_CORE == undefined do (setState "Нет LAYOUT_CORE.ms" kind:#err; return false)
		if not (isValidNode curNode) do (
			curNode = undefined; curFloor = ""; setFloorLabel()
			if loud do setState "Сначала нажми «Назначить пол / стену»" kind:#err
			return false
		)
		local node = undefined
		try (node = LAYOUT_CORE.live curNode curLoops (makeCfg layouts[cur]) curFloor)
		catch (LAYOUT_CORE.lastErr = "Ошибка WOOD PARKET: " + (getCurrentException()))
		if isValidNode node then (
			curNode = node
			setState ("Обновлено: " + curNode.name + " (" + (curNode.numfaces as string) + " полиг.)") kind:#ok
			true
		) else (
			setState (if LAYOUT_CORE.lastErr != "" then LAYOUT_CORE.lastErr else "Не удалось перестроить паркет") kind:#err
			false
		)
	),

	fn liveBuild = (if (tgVal "live") and (isValidNode curNode) do build false),

	fn assign = (
		if LAYOUT_CORE == undefined do (setState "Нет LAYOUT_CORE.ms" kind:#err; return undefined)
		local sel = selection as array
		if sel.count == 1 and (LAYOUT_CORE.isResult sel[1] "PARKET") do (
			local m = LAYOUT_CORE.readMeta sel[1]
			if m != undefined do (
				busy = true; curNode = sel[1]; curLoops = m[2]; curFloor = sel[1].name; setFloorLabel()
				applyCfg m[1]; refresh(); setState ("Подхвачено: " + sel[1].name) kind:#ok; busy = false
			)
			return undefined
		)
		local loops = undefined
		try (loops = LAYOUT_CORE.floorLoops sel flip:(tgVal "flip")) catch (LAYOUT_CORE.lastErr = getCurrentException())
		if loops == undefined or loops.count == 0 do (
			setState (if LAYOUT_CORE.lastErr != "" then LAYOUT_CORE.lastErr else "Выдели пол, стену или сплайн") kind:#err
			return undefined
		)
		curNode = undefined; curLoops = loops; curFloor = if sel.count == 1 then sel[1].name else "Выделение"; setFloorLabel()
		build true
	),

	fn tryAdopt = (
		if busy or LAYOUT_CORE == undefined do return undefined
		if selection.count != 1 do return undefined
		local nd = selection[1]
		if nd == curNode do return undefined
		if not (LAYOUT_CORE.isResult nd "PARKET") do return undefined
		local m = LAYOUT_CORE.readMeta nd
		if m == undefined or m[2].count == 0 do return undefined
		busy = true
		curNode = nd; curLoops = m[2]; curFloor = nd.name; setFloorLabel()
		applyCfg m[1]; refresh()
		setState ("Подхвачено: " + nd.name) kind:#ok
		busy = false
	),

	fn setLay i = (cur = i; refresh(); liveBuild()),
	fn setPreset idx = (
		if idx >= 1 and idx <= presetVals.count do (
			local p = presetVals[idx]
			setNum "L" p.x; setNum "W" p.y
			refresh(); liveBuild()
		)
	),
	fn stepStag v = (setNum "stag" v; refresh(); liveBuild()),
	fn applyField tb = (
		local k = tb.Tag as string
		local s = substituteString (tb.Text) "," "."
		local v = s as float
		if v != undefined then setNum k v else setNum k (numVal k)
		refresh(); liveBuild()
	),
	fn doToggle k = (
		setToggle k (not (tgVal k))
		refresh()
		if k == "flip" and (isValidNode curNode) do assign()
		if k == "rnd" or k == "smart" or k == "uv" do liveBuild()
	),

	fn buildWin rootCtl = (
		setupData()
		root = mkPanel rootCtl cBg
		place root 0 0 520 800

		-- шапка в стиле CreativeLaunch / MOLDING
		local ic = dotNetObject "System.Windows.Forms.PictureBox"
		place ic 14 10 34 34
		ic.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
		local im = loadImg (dir + "icon.png")
		if im != undefined do ic.Image = im
		root.Controls.Add ic
		roundIt ic 8
		local ttl = mkLabel root "WOOD PARKET" 12.0 cText bold:true
		place ttl 56 8 320 22
		local sub = mkLabel root ("паркетная доска · раскладки · v" + version) 8.5 cSub
		place sub 56 28 380 16
		local btnHelp = mkButton root "?" cCard cText bold:true fsz:10.0
		place btnHelp 478 12 28 28
		roundIt btnHelp 0
		dotNet.addEventHandler btnHelp "Click" WPH_onHelp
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
		place cardSurf 12 226 496 76
		roundIt cardSurf 10
		lbFloor = mkLabel cardSurf "Поверхность не назначена" 9 cText
		place lbFloor 12 8 472 18
		local btnAssign = mkButton cardSurf "Назначить пол / стену" cCard cText bold:true fsz:9.5
		place btnAssign 12 34 200 30
		roundIt btnAssign 9
		dotNet.addEventHandler btnAssign "Click" WPH_onAssign
		dotNet.setLifetimeControl btnAssign #dotnet
		mkToggle cardSurf "live" "Обновлять сразу" 218 34 140 30 true
		mkToggle cardSurf "flip" "Другая сторона" 362 34 122 30 false

		-- раскладка (4 карточки)
		local cardLay = mkPanel root cPanel
		place cardLay 12 314 496 104
		roundIt cardLay 10
		local capLay = mkLabel cardLay "Раскладка" 9 cSub
		place capLay 12 4 200 16
		views = #()
		for i = 1 to 4 do (
			local b = dotNetObject "System.Windows.Forms.Button"
			b.Tag = i as string
			b.FlatStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
			b.FlatAppearance.BorderSize = 0
			b.Cursor = hand()
			place b (12 + (i - 1) * 120) 24 112 70
			roundIt b 8
			cardLay.Controls.Add b
			dotNet.addEventHandler b "Click" WPH_onLay
			dotNet.setLifetimeControl b #dotnet
			append views b
		)

		-- размер и укладка
		local cardPar = mkPanel root cPanel
		place cardPar 12 430 496 294
		roundIt cardPar 10
		local capPar = mkLabel cardPar "Размер и укладка" 9 cSub
		place capPar 12 4 200 16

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
		dotNet.addEventHandler ddPreset "SelectedIndexChanged" WPH_onPreset
		dotNet.setLifetimeControl ddPreset #dotnet

		-- колонка A
		mkField cardPar "L" "Длина, мм" 12 28 228
		mkField cardPar "W" "Ширина, мм" 12 58 228
		mkField cardPar "Lmax" "Длина до, мм" 12 88 228
		mkField cardPar "minShift" "Мин. сдвиг, мм" 12 118 228
		mkField cardPar "T" "Толщина, мм" 12 148 228
		mkField cardPar "gap" "Шов, мм" 12 178 228
		mkField cardPar "ch" "Фаска, мм" 12 208 228

		-- колонка B
		mkField cardPar "stag" "Разбежка, %" 256 28 228
		local b0 = mkButton cardPar "0%" cCard cSub fsz:8
		place b0 256 58 53 22; roundIt b0 6; b0.Tag = "0"
		local b4 = mkButton cardPar "1/4" cCard cSub fsz:8
		place b4 313 58 53 22; roundIt b4 6; b4.Tag = "25"
		local b3 = mkButton cardPar "1/3" cCard cSub fsz:8
		place b3 370 58 53 22; roundIt b3 6; b3.Tag = "33.3333"
		local b2 = mkButton cardPar "1/2" cCard cSub fsz:8
		place b2 427 58 57 22; roundIt b2 6; b2.Tag = "50"
		stagBtns = #(b0, b4, b3, b2)
		for b in stagBtns do (
			dotNet.addEventHandler b "Click" WPH_onStag
			dotNet.setLifetimeControl b #dotnet
		)

		mkField cardPar "ang" "Угол ёлочки, °" 256 88 228
		mkField cardPar "rot" "Поворот, °" 256 118 228
		mkField cardPar "x" "Сдвиг X, мм" 256 148 228
		mkField cardPar "y" "Сдвиг Y, мм" 256 178 228
		mkField cardPar "fw" "От стен, мм" 256 208 228

		-- строка материала и переключатели
		mkField cardPar "ids" "Вариации (ID)" 12 238 150
		mkField cardPar "tex" "Текстура, мм" 172 238 150
		mkToggle cardPar "uv" "Случайный UV" 334 238 150 26 true

		mkToggle cardPar "rnd" "Случайная длина (от-до)" 12 266 200 24 false
		mkToggle cardPar "smart" "Умный раскрой (без обрезков)" 224 266 260 24 false

		-- нижняя панель
		local btnGo = mkButton root "ОБНОВИТЬ ПАРКЕТ" cAccent cAccentText bold:true fsz:10.5
		place btnGo 12 734 496 38
		roundIt btnGo 19
		dotNet.addEventHandler btnGo "Click" WPH_onGo
		dotNet.setLifetimeControl btnGo #dotnet

		stDot = mkPanel root cSub
		place stDot 14 784 8 8
		roundIt stDot 0
		lbState = mkLabel root "" 8.5 cSub
		place lbState 28 778 480 20
	),

	fn shutdown = (
		prev = undefined
		views = #()
		stagBtns = #()
	)
)

WP_UI = WPUI()
WP_UI.dir = getFilenamePath (getThisScriptFilename())

fn WPH_onAssign sender e = (WP_UI.assign())
fn WPH_onGo sender e = (if isValidNode WP_UI.curNode then WP_UI.build true else WP_UI.assign())
fn WPH_onHelp sender e = (
	messageBox (
		"WOOD PARKET v" + WP_UI.version + "\n\n" +
		"1. Выделите пол, стену (полигоны Editable Poly) или замкнутый сплайн и нажмите «Назначить пол / стену».\n" +
		"2. Выберите раскладку (Палубная, Ёлочка, Франц. ёлочка, Квадраты), пресет доски, разбежку или угол ёлочки.\n" +
		"3. При включённом «Обновлять сразу» паркет перестраивается автоматически.\n" +
		"4. Выделите созданный объект паркета, чтобы подтянуть его настройки в окно."
	) title:"Справка — WOOD PARKET"
)
fn WPH_onToggle sender e = (WP_UI.doToggle (sender.Tag as string))
fn WPH_onLay sender e = (WP_UI.setLay ((sender.Tag as string) as integer))
fn WPH_onStag sender e = (WP_UI.stepStag ((sender.Tag as string) as float))
fn WPH_onPreset sender e = (WP_UI.setPreset (sender.SelectedIndex + 1))
fn WPH_onField sender e = (WP_UI.applyField sender)
fn WPH_onFieldKey sender e = (
	if e.KeyValue == 13 do (
		e.SuppressKeyPress = true
		WP_UI.applyField sender
	)
)
fn WPH_onFocusIn sender e = (enableAccelerators = false)
fn WPH_onFocusOut sender e = (enableAccelerators = true)

rollout WP_dlg ("WOOD PARKET " + WP_UI.version) width:520 height:800
(
	dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:520 height:800

	on WP_dlg open do (
		WP_UI.buildWin rootCtl
		WP_UI.ready = true
		WP_UI.refresh()
		WP_UI.tryAdopt()
		callbacks.addScript #selectionSetChanged "if WP_UI != undefined do WP_UI.tryAdopt()" id:#WP_Live
	)

	on WP_dlg close do (
		callbacks.removeScripts #selectionSetChanged id:#WP_Live
		enableAccelerators = true
		WP_UI.ready = false
		WP_UI.shutdown()
	)
)

createDialog WP_dlg style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox)
