/*
ZAPIL - усовка 45 в один клик                         v2.14
3ds Max 2022-2027

Для моделей FloorGenerator (и любых плиток/панелей), сходящихся на внешнем углу, а также в дверных/оконных проёмах (стена + откосы и внутренние Г-углы).

Как пользоваться:
  1. Выдели 2 модели (или больше), между которыми нужен угол. Угол из трёх сторон делается сразу.
  2. Нажми "ЗАПИЛ 45". Края плиток у стыка подтянутся к углу со скосом, между ними останется щель.

Щель   - зазор между плитками в стыке, мм.
Захват - на каком расстоянии от плоскости стыка скрипт берёт края плиток, мм.
         30 мм подходит почти всегда. Мелкая плитка/мозаика - уменьши.
         Край плитки далеко от стыка - увеличь.

Объекты не коллапсятся: сверху добавляется модификатор Morpher "ZAPIL_USOVKA".
Удали его (или кнопка "Убрать запил"), чтобы вернуть как было.
На объекте всегда один такой модификатор: повторные нажатия дописывают новые углы в него.

Важно: после запила не меняй параметры FloorGenerator - сдвинутые вершины перепутаются.
Нужно поменять плитку: "Убрать запил" -> правка FloorGenerator -> "ЗАПИЛ 45" снова.
Плитка должна приходить к углу физически корректно (без выступающих плеч и ухода
одной плоскости под другую - такие Т-стыки скрипт пропускает).

Если что-то не получилось, текст ошибки копируется в буфер обмена.
*/

global ZAPIL, ZAPIL_dlg
-- обработчики окна объявляем глобальными: лаунчер грузит скрипт через fileIn из функции,
-- и без этого они остаются локальными и dotNet.addEventHandler получает undefined
global ZAPILUI_apply, ZAPILUI_onKey, ZAPILUI_onLeave, ZAPILUI_onFocusIn, ZAPILUI_onFocusOut
global ZAPILUI_onMake, ZAPILUI_onClear, ZAPILUI_onStatus, ZAPILUI_onHelp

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
try (destroyDialog ZAPIL_dlg) catch ()

struct ZapilCore
(
	version = "2.14",
	prefix = "ZAPIL",
	lastErr = "",
	notes = #(),

	fn modName = (prefix + "_USOVKA"),
	fn mm v = (v * (units.decodeValue "1mm")),
	fn isGeo o = (isValidNode o and superClassOf o == GeometryClass and not isKindOf o TargetObject),

	fn findMod obj = (
		local r = undefined
		for m in obj.modifiers where r == undefined and m.name == (modName()) do r = m
		r
	),

	-- нормаль плитки (тонкая ось габарита) и толщина, в мире
	fn thinInfo obj = (
		local tm = obj.transform
		local bb = nodeGetBoundingBox obj tm
		local sz = bb[2] - bb[1]
		local rows = #(tm.row1, tm.row2, tm.row3)
		local s = #(sz.x * (length tm.row1), sz.y * (length tm.row2), sz.z * (length tm.row3))
		local li = 1
		for i = 2 to 3 where s[i] < s[li] do li = i
		#(normalize rows[li], s[li], ((bb[1] + bb[2]) * 0.5) * tm)
	),

	-- все вершины объекта в мире (результат всего стека)
	fn worldVerts obj = (
		local m = snapshotAsMesh obj
		local a = for i = 1 to m.numverts collect (getVert m i)
		delete m
		a
	),
	fn worldVert obj idx = (
		local m = snapshotAsMesh obj
		local p = getVert m idx
		delete m
		p
	),

	-- данные меша в мире: #(verts, faces, normalAxis, thickness, frontSign)
	-- frontSign (±1 для односторонних плиток вроде FloorGenerator, 0 для замкнутых боксов)
	-- определяется по площади полигонов с учётом Mirror (отрицательного Scale), а не по числу вершин
	fn meshData obj = (
		local ia = thinInfo obj
		local n0 = ia[1]
		local m = snapshotAsMesh obj
		local nv = m.numverts
		local nf = m.numfaces
		local verts = for i = 1 to nv collect (getVert m i)
		local faces = for f = 1 to nf collect (getFace m f)
		local otm = obj.objecttransform
		local flip = if (dot (cross otm.row1 otm.row2) otm.row3) < 0.0 then -1.0 else 1.0
		local aPlus = 0.0; local aMinus = 0.0; local totalA = 0.0
		local bestFaceA = -1.0; local bestFaceN = n0
		for f = 1 to nf do (
			local fc = faces[f]
			local p1 = verts[fc.x as integer]
			local cr = cross (verts[fc.y as integer] - p1) (verts[fc.z as integer] - p1)
			local a2 = length cr
			if a2 > 1e-7 do (
				totalA += a2
				local fnrm = (cr / a2) * flip
				if a2 > bestFaceA do (bestFaceA = a2; bestFaceN = fnrm)
				local c = dot fnrm n0
				if c > 0.85 then aPlus += a2
				else if c < -0.85 do aMinus += a2
			)
		)
		-- если на наклонной стене был Reset XForm / Detach и локальная ось OBB не совпала с плоскостью плитки
		if totalA > 0.0 and (aPlus + aMinus) < (totalA * 0.25) do (
			local nPlus = 0.0; local nMinus = 0.0
			for f = 1 to nf do (
				local fc = faces[f]
				local p1 = verts[fc.x as integer]
				local cr = cross (verts[fc.y as integer] - p1) (verts[fc.z as integer] - p1)
				local a2 = length cr
				if a2 > 1e-7 do (
					local fnrm = (cr / a2) * flip
					local c = dot fnrm bestFaceN
					if c > 0.85 then nPlus += a2
					else if c < -0.85 do nMinus += a2
				)
			)
			if (nPlus + nMinus) > ((aPlus + aMinus) * 1.5) do (
				n0 = bestFaceN
				aPlus = nPlus
				aMinus = nMinus
			)
		)
		local dMin = 1e30; local dMax = -1e30
		for v in verts do (
			local d = dot v n0
			if d < dMin do dMin = d
			if d > dMax do dMax = d
		)
		local thick = amax (mm 0.1) (dMax - dMin)
		local fSign = if aPlus > (aMinus * 2.5) then 1 else if aMinus > (aPlus * 2.5) then -1 else 0
		delete m
		#(verts, faces, n0, thick, fSign)
	),

	-- проверка по поперечным сечениям треугольников вдоль линии стыка:
	-- inner=false (внешний Г-угол): плитка подходит со стороны -u и не идёт дальше за угол в +u
	-- inner=true  (внутренний Г-угол, например стена и потолок проёма): плитка идёт в +u и не проходит сквозь угол в -u (отсекает Т-стыки)
	fn isCornerSide verts faces p e na u eStart eEnd thick lim tol inner:false = (
		local probes = if eEnd <= (eStart + (mm 1.0)) then #((eStart + eEnd) * 0.5) else (
			local sp = eEnd - eStart
			#(eStart + sp * 0.25, eStart + sp * 0.5, eStart + sp * 0.75)
		)
		local bodyLo = if inner then (mm 0.5) else -(lim + (mm 40.0))
		local bodyHi = if inner then (lim + (mm 40.0)) else -(mm 0.5)
		local pastLo = if inner then -(tol + (mm 25.0)) else (tol + (mm 1.0))
		local pastHi = if inner then -(tol + (mm 1.0)) else (tol + (mm 25.0))
		local depthLo = -(thick + lim)
		local hasBody = false

		for f = 1 to faces.count do (
			local fc = faces[f]
			local r1 = verts[fc.x as integer] - p
			local r2 = verts[fc.y as integer] - p
			local r3 = verts[fc.z as integer] - p
			if (amax (amax (dot r1 na) (dot r2 na)) (dot r3 na)) >= depthLo do (
				local e1 = dot r1 e; local e2 = dot r2 e; local e3 = dot r3 e
				local tMin = amin (amin e1 e2) e3
				local tMax = amax (amax e1 e2) e3
				local x1 = 0.0; local x2 = 0.0; local x3 = 0.0; local xReady = false
				for ep in probes where ep >= tMin and ep <= tMax do (
					if not xReady do (x1 = dot r1 u; x2 = dot r2 u; x3 = dot r3 u; xReady = true)
					local xLo = 1e30; local xHi = -1e30; local hit = false
					if (e1 <= ep and e2 >= ep) or (e2 <= ep and e1 >= ep) do (
						local x = if (abs (e2 - e1)) < 1e-5 then (x1 + x2) * 0.5 else (x1 + (x2 - x1) * ((ep - e1) / (e2 - e1)))
						if x < xLo do xLo = x; if x > xHi do xHi = x; hit = true
					)
					if (e2 <= ep and e3 >= ep) or (e3 <= ep and e2 >= ep) do (
						local x = if (abs (e3 - e2)) < 1e-5 then (x2 + x3) * 0.5 else (x2 + (x3 - x2) * ((ep - e2) / (e3 - e2)))
						if x < xLo do xLo = x; if x > xHi do xHi = x; hit = true
					)
					if (e3 <= ep and e1 >= ep) or (e1 <= ep and e3 >= ep) do (
						local x = if (abs (e1 - e3)) < 1e-5 then (x3 + x1) * 0.5 else (x3 + (x1 - x3) * ((ep - e3) / (e1 - e3)))
						if x < xLo do xLo = x; if x > xHi do xHi = x; hit = true
					)
					if hit do (
						if xHi >= pastLo and xLo <= pastHi do return false
						if xHi >= bodyLo and xLo <= bodyHi do hasBody = true
					)
				)
			)
		)
		hasBody
	),

	-- план запила для пары: #(#(индексы, сдвиги, направление) для A, то же для B) или undefined
	fn pairPlan a b grab gap = (
		local da = meshData a
		local db = meshData b
		local va = da[1]; local faFaces = da[2]; local na0 = da[3]; local thickA = da[4]; local fa = da[5]
		local vb = db[1]; local fbFaces = db[2]; local nb0 = db[3]; local thickB = db[4]; local fb = db[5]
		if (abs (dot na0 nb0)) > 0.985 do return undefined          -- почти параллельны - это не угол
		local maxThick = amax thickA thickB
		local lim = grab + 2.0 * maxThick                           -- радиус поиска краевых вершин у линии угла
		local tolOuter = amax (mm 5.0) (grab * 0.8 + maxThick * 0.5)
		local tolInner = amax (mm 5.0) (grab * 0.8 + maxThick)
		local h = gap * 0.5
		local modes = if (fa != 0 or fb != 0) then #(false, true) else #(false)

		for isInner in modes do (
			local tol = if isInner then tolInner else tolOuter
			local hs = if isInner then -h else h
			for sA in #(1.0, -1.0) do (
				if fa != 0 and (sA as integer) != fa do continue
				for sB in #(1.0, -1.0) do (
					if fb != 0 and (sB as integer) != fb do continue
					local na = na0 * sA
					local nb = nb0 * sB
					local k = dot na nb
					if (abs k) > 0.985 do continue
					local dA = -1e30
					for v in va do (local d = dot v na; if d > dA do dA = d)
					local dB = -1e30
					for v in vb do (local d = dot v nb; if d > dB do dB = d)
					-- линия угла = пересечение лицевых плоскостей
					local den = 1.0 - k * k
					local p = (na * (dA - dB * k) + nb * (dB - dA * k)) / den
					local e = normalize (cross na nb)
					-- находим участок стыка вдоль линии e по вершинам вблизи самой линии угла
					local eMinA = 1e30; local eMaxA = -1e30; local cntA = 0
					for v in va do (
						local r = v - p
						local te = dot r e
						if (length (r - e * te)) < lim do (
							if te < eMinA do eMinA = te
							if te > eMaxA do eMaxA = te
							cntA += 1
						)
					)
					if cntA == 0 do continue
					local eMinB = 1e30; local eMaxB = -1e30; local cntB = 0
					for v in vb do (
						local r = v - p
						local te = dot r e
						if (length (r - e * te)) < lim do (
							if te < eMinB do eMinB = te
							if te > eMaxB do eMaxB = te
							cntB += 1
						)
					)
					if cntB == 0 do continue
					local eStart = amax eMinA eMinB
					local eEnd = amin eMaxA eMaxB
					if eEnd < (eStart - grab) do continue
					-- плоскость скоса и направления вдоль плиток
					local m = normalize (na - nb)
					local uA = normalize (nb - na * k)
					local uB = normalize (na - nb * k)
					-- проверяем по сечениям полигонов тип угла (внешний/внутренний Г-угол, отсекая Т-стыки)
					if not (isCornerSide va faFaces p e na uA eStart eEnd thickA lim tol inner:isInner) do continue
					if not (isCornerSide vb fbFaces p e nb uB eStart eEnd thickB lim tol inner:isInner) do continue
					local muA = dot m uA
					local muB = dot m uB
					-- запас lim на концах стыка гарантирует захват угловых вершин проёма без цепляния дальних швов стены
					local eLo = eStart - lim
					local eHi = eEnd + lim
					local idxA = #(); local tA = #()
					for i = 1 to va.count do (
						local r = va[i] - p
						local te = dot r e
						if te >= eLo and te <= eHi do (
							local s = dot r m
							if (abs s) < grab and (length (r - e * te)) < lim do (
								append idxA i
								append tA ((hs - s) / muA)
							)
						)
					)
					local idxB = #(); local tB = #()
					for i = 1 to vb.count do (
						local r = vb[i] - p
						local te = dot r e
						if te >= eLo and te <= eHi do (
							local s = dot r m
							if (abs s) < grab and (length (r - e * te)) < lim do (
								append idxB i
								append tB (-(hs + s) / muB)
							)
						)
					)
					if idxA.count > 0 and idxB.count > 0 do return #(#(idxA, tA, uA), #(idxB, tB, uB))
				)
			)
		)
		append notes (a.name + " / " + b.name + ": не Г-образный угол (Т-стык/выступ) или нет вершин в зоне Захвата")
		undefined
	),

	-- модификатор ZAPIL_USOVKA: Morpher сверху стека (старый пустой Edit Poly из v2.0 заменяется)
	fn ensureMorph obj = (
		local m = findMod obj
		if m != undefined and classOf m != Morpher do (deleteModifier obj m; m = undefined)
		if m == undefined do (
			m = Morpher()
			m.name = modName()
			addModifier obj m
		)
		m
	),

	-- считает новую форму объекта и записывает её в канал 1 Morpher на 100%
	fn applyObj obj plan = (
		local mo = findMod obj
		local idxs = plan[1]
		local ts = plan[2]
		local u = plan[3]
		local msh = snapshotAsMesh obj
		local n = msh.numverts
		local wp = for i = 1 to n collect (getVert msh i)
		for j = 1 to idxs.count do wp[idxs[j]] = wp[idxs[j]] + u * ts[j]
		local inv = inverse obj.objecttransform
		for i = 1 to n do setVert msh i (wp[i] * inv)
		local t = Editable_Mesh()
		t.mesh = msh
		t.name = uniqueName (prefix + "_tmp")
		local ok = false
		try (ok = WM3_MC_BuildFromNode mo 1 t) catch (lastErr = "Morpher: " + (getCurrentException()))
		delete t
		delete msh
		if ok do WM3_MC_SetValue mo 1 100.0
		-- проверка: вершина действительно встала куда нужно
		local probe = idxs[1]
		local got = worldVert obj probe
		local dev = distance got wp[probe]
		if not ok or dev > (mm 0.01) do (
			if lastErr == "" do lastErr = "Morpher на " + obj.name + " не применил форму. Отклонение " + ((dev / (mm 1.0)) as string) + " мм, вершина " + (probe as string) + ", вершин в объекте " + (n as string) + "."
			return false
		)
		true
	),

	fn run objs gapMM grabMM = (
		lastErr = ""
		notes = #()
		local tiles = for o in objs where isGeo o collect o
		if tiles.count < 2 do (lastErr = "Выдели хотя бы 2 модели (плитки FloorGenerator)."; return 0)
		local gap = mm gapMM
		local grab = mm grabMM
		for o in tiles do (
			local ep = ensureMorph o
			if o.modifiers[1] != ep do (
				lastErr = "У " + o.name + " модификатор " + (modName()) + " не верхний в стеке. Перетащи его наверх или нажми «Убрать запил»."
				return 0
			)
		)
		local done = 0
		for i = 1 to tiles.count - 1 while lastErr == "" do
			for j = i + 1 to tiles.count while lastErr == "" do (
				local plan = pairPlan tiles[i] tiles[j] grab gap
				if plan != undefined do (
					if (applyObj tiles[i] plan[1]) and (applyObj tiles[j] plan[2]) do done += 1
				)
			)
		select tiles
		if done == 0 and lastErr == "" do (
			lastErr = "Угол не найден. Проверь, что модели сходятся на внешнем углу, или увеличь Захват."
			for n in notes do lastErr += "\n" + n
		)
		done
	),

	fn clear objs = (
		local n = 0
		for o in objs where isGeo o do
			for i = o.modifiers.count to 1 by -1 where (matchPattern o.modifiers[i].name pattern:(prefix + "_*")) do (deleteModifier o i; n += 1)
		n
	)
)
ZAPIL = ZapilCore()

/* ---------- окно в стиле CreativeLaunch ----------
   Тёплая тёмная тема, карточки со скруглением, строка состояния с точкой.
   Окно фиксированное 300x410: превью 226x120, два поля, две кнопки. */

global ZAPIL_UI

struct ZapilUI
(
	dir = "",
	root = undefined, prev = undefined,
	tbGap = undefined, tbGrab = undefined,
	btnMake = undefined, btnClear = undefined, btnHelp = undefined, lbState = undefined, stDot = undefined,
	gapV = 1.0, grabV = 30.0,
	lastErr = "",
	pW = 300, pH = 410,

	-- цвета, как у CreativeLaunch
	cBg = color 36 31 27, cPanel = color 44 38 33, cCard = color 54 46 40,
	cInput = color 28 24 21, cText = color 238 228 214, cSub = color 168 152 136,
	cAccent = color 224 138 74, cAccentText = color 30 22 16, cLine = color 74 63 54,
	cOk = color 130 196 112, cErr = color 226 92 80,

	fn dc c = ((dotNetClass "System.Drawing.Color").FromArgb 255 (c.r as integer) (c.g as integer) (c.b as integer)),
	fn rgba r g b a:255 = ((dotNetClass "System.Drawing.Color").FromArgb a r g b),
	fn pt x y = (dotNetObject "System.Drawing.Point" (x as integer) (y as integer)),
	fn sz w h = (dotNetObject "System.Drawing.Size" (w as integer) (h as integer)),
	fn place ctl x y w h = (ctl.Location = pt x y; ctl.Size = sz (amax 1 w) (amax 1 h)),
	fn hand = ((dotNetClass "System.Windows.Forms.Cursors").Hand),

	-- скругление элемента (r = 0 - овал)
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
		l.TextAlign = if align == #center then CA.MiddleCenter else CA.MiddleLeft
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

	-- строка «подпись + поле ввода» в карточке
	fn field parent cap val key x y w h = (
		local card = mkPanel parent cCard
		place card x y w h
		roundIt card 9
		local l = mkLabel card cap 9 cSub
		place l 12 0 140 h
		l.Tag = key
		local bx = mkPanel card cInput
		place bx (w - 70) 8 58 22
		roundIt bx 6
		local tb = dotNetObject "System.Windows.Forms.TextBox"
		tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
		tb.TextAlign = (dotNetClass "System.Windows.Forms.HorizontalAlignment").Center
		tb.Font = CL_font 10 bold:true
		tb.BackColor = dc cInput
		tb.ForeColor = dc cText
		tb.Text = formattedPrint val format:".1f"
		tb.Tag = key
		place tb 2 2 54 18
		bx.Controls.Add tb
		dotNet.addEventHandler tb "KeyDown" ZAPILUI_onKey
		dotNet.addEventHandler tb "Leave" ZAPILUI_onLeave
		dotNet.addEventHandler tb "GotFocus" ZAPILUI_onFocusIn
		dotNet.addEventHandler tb "LostFocus" ZAPILUI_onFocusOut
		dotNet.setLifetimeControl tb #dotnet
		if key == "gap" then tbGap = tb else tbGrab = tb
		card
	),

	fn setState txt kind:#idle = (
		if lbState == undefined do return undefined
		lbState.Text = txt
		if stDot != undefined do stDot.BackColor = dc (if kind == #ok then cOk else if kind == #err then cErr else cSub)
	),

	-- число из поля: запятая как разделитель, выход за диапазон - обрезка
	fn applyField key txt = (
		local v = (substituteString (txt as string) "," ".") as float
		if v != undefined do (
			if key == "gap" then gapV = amin 20.0 (amax 0.0 v)
			else grabV = amin 300.0 (amax 1.0 v)
		)
		if key == "gap" then (if tbGap != undefined do tbGap.Text = formattedPrint gapV format:".1f")
		else (if tbGrab != undefined do tbGrab.Text = formattedPrint grabV format:".1f")
		try (draw()) catch ()
	),

	fn showErr = (
		if lastErr == "" do return undefined
		messageBox lastErr title:"ZAPIL"
	),

	/* ---------- схема угла ---------- */

	fn pf x y = (dotNetObject "System.Drawing.PointF" x y),
	fn poly pts = (dotNet.ValueToDotNetObject (for p in pts collect (pf p.x p.y)) (dotNetClass "System.Drawing.PointF[]")),

	fn draw = (
		if prev == undefined do return undefined
		local w = 226
		local h = 120
		local bmp = dotNetObject "System.Drawing.Bitmap" w h
		local g = (dotNetClass "System.Drawing.Graphics").FromImage bmp
		g.SmoothingMode = (dotNetClass "System.Drawing.Drawing2D.SmoothingMode").AntiAlias
		g.Clear (rgba 40 36 33)
		-- стена
		local wall = dotNetObject "System.Drawing.SolidBrush" (rgba 62 55 49)
		g.FillRectangle wall 30 50 120 62
		local hp = dotNetObject "System.Drawing.Pen" (rgba 84 74 66) 1.0
		for k = 0 to 12 do g.DrawLine hp (30 + k * 12) 112 (30 + k * 12 + 50) 50
		g.FillRectangle (dotNetObject "System.Drawing.SolidBrush" (rgba 40 36 33)) 150 50 76 70
		g.FillRectangle (dotNetObject "System.Drawing.SolidBrush" (rgba 40 36 33)) 0 112 226 8
		-- плитки
		local gp = amin 10.0 (amax 2.0 (1.5 + gapV * 1.6))
		local n = [0.7071, 0.7071, 0] * (gp * 0.5)
		local oc = [170, 32, 0]
		local ic = [150, 52, 0]
		local tileB = dotNetObject "System.Drawing.SolidBrush" (rgba 226 216 204)
		local edge = dotNetObject "System.Drawing.Pen" (rgba 150 140 130) 1.0
		local pa = poly #([30, 32, 0], oc - n, ic - n, [30, 52, 0])
		local pb = poly #(ic + n, oc + n, [170, 112, 0] + [n.x, 0, 0], [150, 112, 0] + [n.x, 0, 0])
		g.FillPolygon tileB pa
		g.DrawPolygon edge pa
		g.FillPolygon tileB pb
		g.DrawPolygon edge pb
		-- плоскость стыка
		local dash = dotNetObject "System.Drawing.Pen" (rgba 240 150 70) 1.5
		dash.DashStyle = (dotNetClass "System.Drawing.Drawing2D.DashStyle").Dash
		g.DrawLine dash 138 64 186 16
		-- подписи
		CL_text g "45°" (CL_font 9.0 bold:true) 186 4 40 18 (rgba 240 150 70) align:#top
		CL_text g ("щель " + (formattedPrint gapV format:".1f") + " мм") (CL_font 8.0) 160 58 66 18 (rgba 220 220 220) align:#top
		CL_text g "стена" (CL_font 8.0) 70 74 60 18 (rgba 150 150 156) align:#top
		g.Dispose()
		local old = prev.Image
		prev.Image = CL_hold bmp slot:"zapil_scheme"
		if old != undefined do (try (old.Dispose()) catch ())
	),

	/* ---------- сборка окна ---------- */

	fn build rootCtl = (
		root = mkPanel rootCtl cBg
		place root 0 0 pW pH
		-- шапка
		local ic = dotNetObject "System.Windows.Forms.PictureBox"
		place ic 12 10 30 30
		ic.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
		local im = loadImg (dir + "icon.png")
		if im != undefined do ic.Image = im
		root.Controls.Add ic
		local t = mkLabel root ("ZAPIL " + ZAPIL.version) 11.5 cText bold:true
		place t 52 8 206 22
		local s = mkLabel root "Усовка плитки 45° в один клик" 8.5 cSub
		place s 52 28 206 16
		btnHelp = mkButton root "?" cCard cText bold:true fsz:9.5
		place btnHelp 264 12 24 24
		roundIt btnHelp 6
		-- превью
		local cardP = mkPanel root cPanel
		place cardP 12 50 276 132
		roundIt cardP 10
		prev = dotNetObject "System.Windows.Forms.PictureBox"
		place prev 25 6 226 120
		prev.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Normal
		cardP.Controls.Add prev
		-- подсказка
		local hint = mkLabel root "Выдели модели, сходящиеся в углу" 8.5 cSub
		place hint 14 190 272 16
		-- поля
		field root "Щель, мм" gapV "gap" 12 210 276 38
		field root "Захват, мм" grabV "grab" 12 254 276 38
		-- кнопки
		btnMake = mkButton root "ЗАПИЛ 45" cAccent cAccentText bold:true fsz:11
		place btnMake 12 304 276 40
		roundIt btnMake 12
		btnClear = mkButton root "Убрать запил" cCard cText fsz:9.5
		place btnClear 12 350 276 32
		roundIt btnClear 10
		-- статус
		stDot = mkPanel root cSub
		place stDot 14 392 8 8
		roundIt stDot 0
		lbState = mkLabel root "" 8.5 cSub
		place lbState 28 386 260 20
		lbState.Cursor = hand()
		dotNet.addEventHandler btnMake "Click" ZAPILUI_onMake
		dotNet.addEventHandler btnClear "Click" ZAPILUI_onClear
		dotNet.addEventHandler btnHelp "Click" ZAPILUI_onHelp
		dotNet.addEventHandler lbState "Click" ZAPILUI_onStatus
		for c in #(btnMake, btnClear, btnHelp, lbState) do dotNet.setLifetimeControl c #dotnet
		draw()
	),

	fn shutdown = (
		try (
			local old = prev.Image
			prev.Image = undefined
			if old != undefined do old.Dispose()
		) catch ()
		prev = undefined
		stDot = undefined
		lbState = undefined
	),

	/* ---------- действия ---------- */

	fn geoSel = (for o in selection where ZAPIL.isGeo o collect o),

	-- значения из полей: кнопка-надпись не забирает фокус, поэтому Leave может не сработать
	fn commit = (
		if tbGap != undefined do (
			local vg = (substituteString (tbGap.Text as string) "," ".") as float
			if vg != undefined do gapV = amin 20.0 (amax 0.0 vg)
			tbGap.Text = formattedPrint gapV format:".1f"
		)
		if tbGrab != undefined do (
			local vw = (substituteString (tbGrab.Text as string) "," ".") as float
			if vw != undefined do grabV = amin 300.0 (amax 1.0 vw)
			tbGrab.Text = formattedPrint grabV format:".1f"
		)
	),

	fn showHelp = (
		local msg = "ZAPIL " + ZAPIL.version + " — усовка плитки 45° в один клик\n\n"
		msg += "Как пользоваться:\n"
		msg += "1. Выдели 2 или более моделей (плитки FloorGenerator, панели), сходящиеся в углу (внешнем, в проёме или внутреннем Г-углу).\n"
		msg += "2. Нажми «ЗАПИЛ 45».\n\n"
		msg += "Параметры:\n"
		msg += "• Щель — зазор между плитками в стыке, мм.\n"
		msg += "• Захват — расстояние от линии угла для поиска краевых вершин, мм.\n\n"
		msg += "ВАЖНО:\n"
		msg += "• Плитка должна приходить к углу физически корректно (без выступающих плеч и ухода одной плоскости под другую — такие Т-стыки скрипт пропускает).\n"
		msg += "• После запила не меняй параметры FloorGenerator — сначала нажми «Убрать запил», поправь плитку и нажми «ЗАПИЛ 45» снова."
		messageBox msg title:("ZAPIL " + ZAPIL.version + " — Справка")
	),

	fn doMake = (
		local n = 0
		lastErr = ""
		commit()
		undo "ZAPIL усовка" on (
			try (n = ZAPIL.run (geoSel()) gapV grabV)
			catch (lastErr = "Ошибка ZAPIL " + ZAPIL.version + ": " + (getCurrentException()))
		)
		if lastErr == "" do lastErr = ZAPIL.lastErr
		if n > 0 and lastErr == "" then setState ("Готово, углов: " + (n as string)) kind:#ok
		else (
			try (setClipboardText lastErr) catch ()
			setState "Не получилось, текст ошибки в буфере обмена" kind:#err
		)
	),

	fn doClear = (
		local n = 0
		commit()
		undo "ZAPIL убрать" on (n = ZAPIL.clear (geoSel()))
		lastErr = ""
		setState ("Убрано модификаторов: " + (n as string)) kind:#idle
	)
)

/* ---------- события ---------- */

fn ZAPILUI_apply sender = (ZAPIL_UI.applyField (sender.Tag as string) sender.Text)
fn ZAPILUI_onKey sender e = (
	if e.KeyValue == 13 do (
		e.SuppressKeyPress = true
		ZAPILUI_apply sender
	)
)
fn ZAPILUI_onLeave sender e = (ZAPILUI_apply sender)
fn ZAPILUI_onFocusIn sender e = (enableAccelerators = false)
fn ZAPILUI_onFocusOut sender e = (enableAccelerators = true)
fn ZAPILUI_onMake sender e = (ZAPIL_UI.doMake())
fn ZAPILUI_onClear sender e = (ZAPIL_UI.doClear())
fn ZAPILUI_onHelp sender e = (ZAPIL_UI.showHelp())
fn ZAPILUI_onStatus sender e = (ZAPIL_UI.showErr())

ZAPIL_UI = ZapilUI()
ZAPIL_UI.dir = getFilenamePath (getThisScriptFilename())

rollout ZAPIL_dlg ("ZAPIL " + ZAPIL.version + " - усовка 45") width:300 height:410
(
	dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:300 height:410

	on ZAPIL_dlg open do (
		try (ZAPIL_UI.build rootCtl)
		catch (messageBox ("ZAPIL не смог построить окно:\n" + (getCurrentException())) title:"ZAPIL")
	)
	on ZAPIL_dlg close do (try (ZAPIL_UI.shutdown()) catch ())
)

createDialog ZAPIL_dlg style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox)
