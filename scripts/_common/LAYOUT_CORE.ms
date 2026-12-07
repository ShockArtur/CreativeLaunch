/*
LAYOUT_CORE - общий движок раскладки плитки и паркета      v2.5
3ds Max 2022-2027

Используется скриптами MARBLE_TILES и WOOD_PARKET. Сам по себе окна не открывает.

Что умеет:
  - пол или стена: верхняя сторона объекта (у стены - самая большая, смотрящая на зрителя),
    выделенные полигоны Editable Poly или замкнутые сплайны в любой плоскости;
  - узоры: прямая (с разбежкой), диагональ, ёлочка, мельница, два квадрата, октагон, палубная (случайная длина),
    французская ёлочка (угол), квадраты;
  - обрезка по контуру (в том числе Г-образные комнаты), отступ от стен;
  - шов, толщина, фаска, Material ID 1..N, UV вдоль доски со случайным сдвигом;
  - умный раскрой (сдвиг раскладки, чтобы у стен не было узких обрезков);
  - затирка (отдельный объект шва под плиткой);
  - живой пол: настройки и контур хранятся в объекте, перестройка в тот же объект.

Ограничение v2.2: отверстия в полу (колонны) не вырезаются, плитка ляжет поверх.
*/

global LAYOUT_CORE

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

struct LayoutCfg
(
	kind = "TILES",          -- имя результата
	layout = #straight,      -- #straight #diagonal #herring #pinwheel #pythagor #octagon #deck #french #squares
	L = 600.0, W = 600.0,    -- мм
	rnd = false, Lmax = 600.0, Wmax = 600.0, minShift = 150.0,
	T = 12.0, gap = 2.0, chamfer = 1.0,
	stagger = 0.0,           -- 0..1 доля длины
	rot = 0.0, offX = 0.0, offY = 0.0, fromWalls = 0.0,
	ang = 45.0,              -- угол французской ёлочки
	ins = 300.0,             -- вставка: маленький квадрат (мельница, 2 квадрата, октагон)
	insID = false,           -- вставке отдельный Material ID (вариации + 1)
	smart = false,
	ids = 1, tex = 1000.0, randUV = true,
	grout = false, groutDepth = 1.0,
	seed = 12345
)

struct LayoutCore
(
	version = "2.5",
	prefix = "CL",
	lastErr = "",
	previewErr = "",
	notes = #(),

	fn mm v = (v * (units.decodeValue "1mm")),

	/* ---------- 2D-геометрия (point3, z не используется) ---------- */

	fn area2 pts = (
		local a = 0.0
		local n = pts.count
		for i = 1 to n do (
			local p = pts[i]
			local q = pts[if i == n then 1 else i + 1]
			a += p.x * q.y - q.x * p.y
		)
		a * 0.5
	),
	fn ccw pts = (if (area2 pts) < 0 then (for i = pts.count to 1 by -1 collect pts[i]) else pts),
	fn rot2 p a = ([p.x * (cos a) - p.y * (sin a), p.x * (sin a) + p.y * (cos a), 0.0]),
	fn flat p = ([p.x, p.y, 0.0]),
	fn bbox2 pts = (
		local b = #(1e30, 1e30, -1e30, -1e30)
		for p in pts do (
			if p.x < b[1] do b[1] = p.x
			if p.y < b[2] do b[2] = p.y
			if p.x > b[3] do b[3] = p.x
			if p.y > b[4] do b[4] = p.y
		)
		b
	),
	fn boxHit a b = (not (a[3] < b[1] or a[1] > b[3] or a[4] < b[2] or a[2] > b[4])),
	fn rectPts x y w h = (#([x, y, 0.0], [x + w, y, 0.0], [x + w, y + h, 0.0], [x, y + h, 0.0])),

	-- убрать совпадающие и лежащие на одной прямой точки
	fn cleanPoly pts eps = (
		local out = #()
		for p in pts do (if out.count == 0 or (distance p out[out.count]) > eps do append out p)
		if out.count > 1 and (distance out[1] out[out.count]) <= eps do deleteItem out out.count
		local changed = true
		while changed and out.count >= 3 do (
			changed = false
			local n = out.count
			for i = 1 to n while not changed do (
				local a = out[if i == 1 then n else i - 1]
				local b = out[i]
				local c = out[if i == n then 1 else i + 1]
				local cr = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
				if (abs cr) <= eps * (distance a c) do (deleteItem out i; changed = true)
			)
		)
		out
	),

	-- обрезка многоугольника subj (любой формы) выпуклым clip (против часовой)
	fn clipConvex subj clip = (
		local out = subj
		local n = clip.count
		for i = 1 to n while out.count > 0 do (
			local a = clip[i]
			local b = clip[if i == n then 1 else i + 1]
			local inp = out
			out = #()
			local m = inp.count
			for j = 1 to m do (
				local p = inp[j]
				local q = inp[if j == m then 1 else j + 1]
				local sp = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
				local sq = (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x)
				if sp >= 0 then (
					append out p
					if sq < 0 do append out (p + (q - p) * (sp / (sp - sq)))
				)
				else if sq >= 0 do append out (p + (q - p) * (sp / (sp - sq)))
			)
		)
		out
	),

	-- отступ внутрь на d (многоугольник против часовой)
	fn offsetIn pts d = (
		local n = pts.count
		local lines = for i = 1 to n collect (
			local a = pts[i]
			local b = pts[if i == n then 1 else i + 1]
			local dv = normalize (b - a)
			#(a + [-dv.y, dv.x, 0.0] * d, dv)
		)
		for i = 1 to n collect (
			local l1 = lines[if i == 1 then n else i - 1]
			local l2 = lines[i]
			local d1 = l1[2]
			local d2 = l2[2]
			local den = d1.x * d2.y - d1.y * d2.x
			if (abs den) < 1e-9 then l2[1]
			else (
				local w = l2[1] - l1[1]
				l1[1] + d1 * ((w.x * d2.y - w.y * d2.x) / den)
			)
		)
	),
	fn insetOk orig ins d = (
		local ok = (area2 ins) > 0
		for i = 1 to orig.count while ok do (if (distance orig[i] ins[i]) > d * 4.0 do ok = false)
		ok
	),

	fn inPoly p pts = (
		local c = false
		local n = pts.count
		local j = n
		for i = 1 to n do (
			local a = pts[i]
			local b = pts[j]
			if ((a.y > p.y) != (b.y > p.y)) and (p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) do c = not c
			j = i
		)
		c
	),

	/* ---------- контур пола ---------- */

	-- граничные контуры набора граней Editable Poly, в мире
	fn loopsFromFaces pobj faces = (
		local cnt = #()
		for f in faces do for e in (polyop.getFaceEdges pobj f) do cnt[e] = (if cnt[e] == undefined then 1 else cnt[e] + 1)
		local bedges = for e = 1 to cnt.count where cnt[e] == 1 collect e
		local adj = #()
		for e in bedges do (
			local vv = polyop.getEdgeVerts pobj e
			for k = 1 to 2 do (
				local v = vv[k]
				if adj[v] == undefined do adj[v] = #()
				append adj[v] vv[3 - k]
			)
		)
		local used = #{}
		local loops = #()
		for e in bedges do (
			local vv = polyop.getEdgeVerts pobj e
			local start = vv[1]
			if not used[start] and not used[vv[2]] do (
				local loop = #(start)
				used[start] = true
				local prev = start
				local cur = vv[2]
				local guard = 0
				while cur != start and guard < 200000 do (
					guard += 1
					append loop cur
					used[cur] = true
					local nextV = undefined
					for o in adj[cur] where nextV == undefined and o != prev and (o == start or not used[o]) do nextV = o
					if nextV == undefined do exit
					prev = cur
					cur = nextV
				)
				if loop.count >= 3 do append loops (for v in loop collect (in coordsys world (polyop.getVert pobj v)))
			)
		)
		loops
	),

	fn shapeLoops o = (
		local t = copy o
		convertToSplineShape t
		local loops = #()
		for s = 1 to (numSplines t) where (isClosed t s) do (
			local pts = #()
			for g = 1 to (numSegments t s) do (
				local steps = if (getSegmentType t s g) == #line then 1 else 8
				for k = 0 to steps - 1 do append pts (interpBezier3D t s g ((k as float) / steps))
			)
			if pts.count >= 3 do append loops pts
		)
		delete t
		loops
	),

	-- направление на зрителя в активном вьюпорте
	fn viewerDir = (
		local d = [0, 0, 1]
		try (d = normalize ((inverse (getViewTM())).row3)) catch ()
		d
	),

	-- нормаль замкнутого контура (метод Ньюэлла)
	fn newell pts = (
		local n = [0, 0, 0]
		local c = pts.count
		for i = 1 to c do (
			local p = pts[i]
			local q = pts[if i == c then 1 else i + 1]
			n += [(p.y - q.y) * (p.z + q.z), (p.z - q.z) * (p.x + q.x), (p.x - q.x) * (p.y + q.y)]
		)
		if (length n) < 1e-9 then [0, 0, 1] else (normalize n)
	),

	-- пол смотрит вверх, стена - на зрителя
	fn orientN n = (
		local nn = normalize n
		if (abs nn.z) > 0.7 then (if nn.z < 0 then (-nn) else nn)
		else (if (dot nn (viewerDir())) < 0 then (-nn) else nn)
	),

	-- плоскость раскладки: row1 - вдоль поверхности (по стене горизонтально), row2 - вверх по стене, row3 - нормаль
	fn frameOf n = (
		local nn = normalize n
		local u = if (abs nn.z) > 0.99 then [1, 0, 0] else (normalize (cross [0, 0, 1] nn))
		local v = normalize (cross nn u)
		matrix3 u v nn [0, 0, 0]
	),

	-- самая большая плоская сторона объекта: пол - верхняя, стена - смотрящая на зрителя. #(нормаль, площадь, грани)
	fn pickFaces pobj = (
		local cl = #()
		for f = 1 to (polyop.getNumFaces pobj) do (
			local n = in coordsys world (polyop.getFaceNormal pobj f)
			local a = polyop.getFaceArea pobj f
			local hit = 0
			for k = 1 to cl.count while hit == 0 do (if (dot cl[k][1] n) > 0.98 do hit = k)
			if hit == 0 then append cl #(n, a, #(f))
			else (
				cl[hit][2] = cl[hit][2] + a
				append cl[hit][3] f
			)
		)
		if cl.count == 0 do return undefined
		local maxA = 0.0
		for c in cl do (if c[2] > maxA do maxA = c[2])
		local vd = viewerDir()
		local best = undefined
		local bestSc = -1e30
		for c in cl where c[2] >= maxA * 0.9 do (
			local sc = if c[1].z > 0.7 then 10.0 else (dot c[1] vd)
			if sc > bestSc do (bestSc = sc; best = c)
		)
		best
	),

	-- все поверхности из выделения: #(#(контур в мире, нормаль), ...). flip - другая сторона
	fn floorLoops objs flip:false = (
		local loops = #()
		for o in objs where isValidNode o do (
			if superClassOf o == Shape then (
				for pts in (shapeLoops o) do (
					local n = orientN (newell pts)
					append loops #(pts, (if flip then (-n) else n))
				)
			)
			else if superClassOf o == GeometryClass do (
				local sel = #{}
				if objs.count == 1 and classOf o == Editable_Poly and subObjectLevel != undefined and subObjectLevel >= 4 do sel = polyop.getFaceSelection o
				if not sel.isEmpty then (
					local n = [0, 0, 0]
					for f in sel do n += (in coordsys world (polyop.getFaceNormal o f)) * (polyop.getFaceArea o f)
					n = if (length n) < 1e-9 then [0, 0, 1] else (normalize n)
					if flip do n = -n
					for pts in (loopsFromFaces o sel) do append loops #(pts, n)
				)
				else (
					local t = copy o
					convertToPoly t
					local best = pickFaces t
					if best != undefined do (
						local n = normalize best[1]
						if flip do n = -n
						for pts in (loopsFromFaces t best[3]) do append loops #(pts, n)
					)
					delete t
				)
			)
		)
		loops
	),

	-- развернуть сторону у готового набора поверхностей
	fn flipLoops loops = (
		for lp in loops collect (if classOf lp[1] == Point3 then #(lp, [0, 0, -1]) else #(lp[1], -lp[2]))
	),

	/* ---------- узоры (в локальной системе раскладки) ---------- */
	-- каждый элемент: #(точки против часовой, направление доски в градусах[, true - вставка])

	fn genRows bb cfg L W Lmax Wmax minShift = (
		local out = #()
		local prevJ = #()
		local j = if cfg.rnd then 0 else ((floor (bb[2] / W)) as integer - 1)
		local y = if cfg.rnd then bb[2] - Wmax else j * W
		while y < bb[4] do (
			local h = if cfg.rnd then (random W Wmax) else W
			local joints = #()
			if cfg.rnd then (
				local x = bb[1] - Lmax * (random 0.0 1.0)
				while x < bb[3] do (
					local len = random L Lmax
					local tries = 0
					while tries < 12 and (for pj in prevJ where (abs (x + len - pj)) < minShift collect pj).count > 0 do (len = random L Lmax; tries += 1)
					local p = rectPts x y len h
					if boxHit (bbox2 p) bb do append out #(p, 0.0)
					x += len
					append joints x
				)
			)
			else (
				local sh = (mod ((j as float) * cfg.stagger) 1.0) * L
				local x = ((floor ((bb[1] - sh) / L)) - 1.0) * L + sh
				while x < bb[3] do (
					local p = rectPts x y L h
					if boxHit (bbox2 p) bb do append out #(p, 0.0)
					x += L
				)
			)
			prevJ = joints
			y += h
			j += 1
		)
		out
	),

	fn genHerring bb L W = (
		local out = #()
		local mn = (ceil (L / W)) as integer + 2
		local n0 = (floor ((bb[1] + bb[2]) / (2.0 * W))) as integer - mn
		local n1 = (ceil ((bb[3] + bb[4]) / (2.0 * W))) as integer + mn
		local m0 = (floor ((bb[1] - bb[4]) / (2.0 * L))) as integer - 2
		local m1 = (ceil ((bb[3] - bb[2]) / (2.0 * L))) as integer + 2
		for n = n0 to n1 do for m = m0 to m1 do (
			local hx = n * W + m * L
			local hy = n * W - m * L
			local ph = rectPts hx hy L W
			if boxHit (bbox2 ph) bb do append out #(ph, 0.0)
			local pv = rectPts (hx + L) (hy + W - L) W L
			if boxHit (bbox2 pv) bb do append out #(pv, 90.0)
		)
		out
	),

	fn genFrench bb L W ang = (
		local out = #()
		local s = W / (sin ang)
		local Ls = L * (sin ang)
		local Lc = L * (cos ang)
		local dl = atan2 Lc Ls
		local dr = atan2 (-Lc) Ls
		for p = ((floor (bb[1] / (2.0 * Ls))) as integer - 1) to ((ceil (bb[3] / (2.0 * Ls))) as integer + 1) do (
			local cx = 2.0 * p * Ls
			for k = ((floor (bb[2] / s)) as integer - 1) to ((ceil ((bb[4] + Lc) / s)) as integer + 1) do (
				local y0 = k * s
				local lp = #([cx - Ls, y0 - Lc, 0.0], [cx, y0, 0.0], [cx, y0 + s, 0.0], [cx - Ls, y0 + s - Lc, 0.0])
				local rp = #([cx, y0, 0.0], [cx + Ls, y0 - Lc, 0.0], [cx + Ls, y0 + s - Lc, 0.0], [cx, y0 + s, 0.0])
				if boxHit (bbox2 lp) bb do append out #(lp, dl)
				if boxHit (bbox2 rp) bb do append out #(rp, dr)
			)
		)
		out
	),

	fn genSquares bb L W = (
		local out = #()
		local n = amax 1 ((floor (L / W + 0.5)) as integer)
		local bw = L / n
		for i = ((floor (bb[1] / L)) as integer - 1) to ((ceil (bb[3] / L)) as integer) do
			for j = ((floor (bb[2] / L)) as integer - 1) to ((ceil (bb[4] / L)) as integer) do (
				local x = i * L
				local y = j * L
				local horiz = (mod (abs (i + j)) 2) == 0
				for k = 0 to n - 1 do (
					local p = if horiz then (rectPts x (y + k * bw) L bw) else (rectPts (x + k * bw) y bw L)
					if boxHit (bbox2 p) bb do append out #(p, (if horiz then 0.0 else 90.0))
				)
			)
		out
	),

	fn genPinwheel bb L W = (
		local out = #()
		if W > L do (local t = L; L = W; W = t)
		local C = L + W
		for i = ((floor (bb[1] / C)) as integer - 1) to ((ceil (bb[3] / C)) as integer) do
			for j = ((floor (bb[2] / C)) as integer - 1) to ((ceil (bb[4] / C)) as integer) do (
				local x = i * C
				local y = j * C
				local ps = #(#(rectPts x y L W, 0.0), #(rectPts (x + L) y W L, 90.0), #(rectPts (x + W) (y + L) L W, 0.0), #(rectPts x (y + W) W L, 90.0))
				if (L - W) > 1e-6 do append ps #(rectPts (x + W) (y + W) (L - W) (L - W), 0.0, true)
				for q in ps where boxHit (bbox2 q[1]) bb do append out q
			)
		out
	),

	-- два квадрата (пифагорова раскладка): большой a, маленький s
	fn genPythag bb a s = (
		local out = #()
		if s > a do (local tmp = a; a = s; s = tmp)
		local D = a * a + s * s
		local cs = #([bb[1], bb[2], 0], [bb[3], bb[2], 0], [bb[3], bb[4], 0], [bb[1], bb[4], 0])
		local iv = for p in cs collect ((p.x * a + p.y * s) / D)
		local jv = for p in cs collect ((p.y * a - p.x * s) / D)
		for i = ((floor (amin iv)) as integer - 2) to ((ceil (amax iv)) as integer + 2) do
			for j = ((floor (amin jv)) as integer - 2) to ((ceil (amax jv)) as integer + 2) do (
				local x = i * a - j * s
				local y = i * s + j * a
				local pb = rectPts x y a a
				if boxHit (bbox2 pb) bb do append out #(pb, 0.0)
				local ps = rectPts (x + a) y s s
				if boxHit (bbox2 ps) bb do append out #(ps, 0.0, true)
			)
		out
	),

	-- октагон со вставкой: квадрат L со срезанными углами + ромб-вставка со стороной s
	fn genOctagon bb L s = (
		local out = #()
		local c = amin (s / (sqrt 2.0)) (L * 0.49)
		for i = ((floor (bb[1] / L)) as integer - 1) to ((ceil (bb[3] / L)) as integer + 1) do
			for j = ((floor (bb[2] / L)) as integer - 1) to ((ceil (bb[4] / L)) as integer + 1) do (
				local x = i * L
				local y = j * L
				local o = #([x + c, y, 0.0], [x + L - c, y, 0.0], [x + L, y + c, 0.0], [x + L, y + L - c, 0.0], [x + L - c, y + L, 0.0], [x + c, y + L, 0.0], [x, y + L - c, 0.0], [x, y + c, 0.0])
				if boxHit (bbox2 o) bb do append out #(o, 0.0)
				local d = #([x, y - c, 0.0], [x + c, y, 0.0], [x, y + c, 0.0], [x - c, y, 0.0])
				if boxHit (bbox2 d) bb do append out #(d, 45.0, true)
			)
		out
	),

	fn baseAngle cfg = (
		if cfg.layout == #diagonal or cfg.layout == #herring then 45.0 else 0.0
	),

	fn genLocal bb cfg L W Lmax Wmax minShift = (
		case cfg.layout of (
			#herring: genHerring bb L W
			#french: genFrench bb L W cfg.ang
			#squares: genSquares bb L W
			#pinwheel: genPinwheel bb L W
			#pythagor: genPythag bb L W
			#octagon: genOctagon bb L W
			default: genRows bb cfg L W Lmax Wmax minShift
		)
	),

	-- период узора для умного раскроя
	fn period cfg L W = (
		case cfg.layout of (
			#french: [2.0 * L * (sin cfg.ang), W / (sin cfg.ang), 0]
			#squares: [2.0 * L, 2.0 * L, 0]
			#pinwheel: [L + W, L + W, 0]
			#pythagor: [L + W, L + W, 0]
			#octagon: [L, L, 0]
			#herring: [L + W, L + W, 0]
			default: [L, W, 0]
		)
	),

	/* ---------- превью для окон ---------- */

	-- шрифты и картинки для окон отдаём во владение .NET (иначе сборщик мусора MAXScript их уничтожает)
	fn keep o slot:"" = (CL_hold o slot:slot),

	fn dnColor c a:255 = ((dotNetClass "System.Drawing.Color").FromArgb a (c.r as integer) (c.g as integer) (c.b as integer)),

	fn dnPts pts px h = (
		local a = for p in pts collect (dotNetObject "System.Drawing.PointF" (p.x * px) (h - p.y * px))
		dotNet.ValueToDotNetObject a (dotNetClass "System.Drawing.PointF[]")
	),

	-- картинка раскладки: cfg в мм, w*h пикселей, zoom - сколько размеров элемента по ширине,
	-- seamCol - цвет шва, baseCol - цвет плитки/доски, caption - подпись внизу ("" - без подписи)
	fn drawPreview cfg pw ph zoom seamCol baseCol caption = (
		previewErr = ""
		local bmp = dotNetObject "System.Drawing.Bitmap" (pw as integer) (ph as integer)
		local g = (dotNetClass "System.Drawing.Graphics").FromImage bmp
		try (g.SmoothingMode = (dotNetClass "System.Drawing.Drawing2D.SmoothingMode").AntiAlias) catch ()
		g.Clear (dnColor seamCol)
		-- плитки
		try (
			local L = cfg.L
			local W = if cfg.layout == #pythagor or cfg.layout == #octagon then cfg.ins else cfg.W
			local Lmax = if cfg.rnd then (amax cfg.L cfg.Lmax) else L
			local Wmax = if cfg.rnd then (amax cfg.W cfg.Wmax) else W
			local viewW = (amax (amax L W) 1.0) * zoom
			local viewH = viewW * ph / pw
			local px = (pw as float) / viewW
			local ang = (baseAngle cfg) + cfg.rot
			local cs = for p in #([0, 0, 0], [viewW, 0, 0], [viewW, viewH, 0], [0, viewH, 0]) collect (rot2 p (-ang))
			local bb = bbox2 cs
			local m = amax Lmax Wmax
			bb = #(bb[1] - m, bb[2] - m, bb[3] + m, bb[4] + m)
			seed 7
			local raw = genLocal bb cfg L W Lmax Wmax cfg.minShift
			local sh = amax (cfg.gap * 0.5) (0.6 / px)
			local nVar = amax 3 cfg.ids
			local bad = 0
			for q in raw do (
				local wp = for p in q[1] collect ((rot2 p ang) + [cfg.offX, cfg.offY, 0.0])
				local ins = offsetIn wp sh
				if ins.count >= 3 and (insetOk wp ins sh) do (
					local k = (random 1 nVar) - (nVar + 1) / 2.0
					local d = k * (if cfg.ids > 1 then 22.0 else 7.0) / nVar * 2.0
					local c = color (amin 255 (amax 0 (baseCol.r + d))) (amin 255 (amax 0 (baseCol.g + d))) (amin 255 (amax 0 (baseCol.b + d * 0.8)))
					if cfg.insID and q.count >= 3 and q[3] == true do c = color 46 44 46
					local br = dotNetObject "System.Drawing.SolidBrush" (dnColor c)
					try (g.FillPolygon br (dnPts ins px ph)) catch (bad += 1; if previewErr == "" do previewErr = "элемент: " + (getCurrentException()))
					br.Dispose()
				)
			)
		)
		catch (previewErr = "плитки: " + (getCurrentException()))
		-- подпись
		if caption != "" do (
			try (
				local f = CL_font 9.0
				local sz = CL_textSize caption f
				local tw = (sz.Width as integer) + 10
				local th = (sz.Height as integer) + 4
				local ty = (ph as integer) - th - 8
				local bx = dotNetObject "System.Drawing.SolidBrush" (dnColor (color 0 0 0) a:175)
				g.FillRectangle bx (6 as integer) ty tw th
				bx.Dispose()
				CL_text g caption f 11 ty (tw - 5) th (dnColor (color 255 255 255))
			)
			catch (if previewErr == "" do previewErr = "подпись: " + (getCurrentException()))
		)
		g.Dispose()
		if previewErr != "" do format "LAYOUT_CORE превью: %\n" previewErr
		bmp
	),

	-- поставить картинку в PictureBox или кнопку, освободив старую
	fn setImage ctl bmp = (
		local old = ctl.Image
		ctl.Image = CL_hold bmp slot:(CL_slotOf ctl)
		if old != undefined do (try (old.Dispose()) catch ())
	),

	-- кнопка-картинка раскладки
	fn styleThumb b txt sel = (
		b.FlatStyle = (dotNetClass "System.Windows.Forms.FlatStyle").Flat
		b.BackColor = dnColor (if sel then (color 95 72 48) else (color 58 58 58))
		b.ForeColor = dnColor (color 235 235 235)
		b.FlatAppearance.BorderColor = dnColor (if sel then (color 240 150 70) else (color 80 80 80))
		b.FlatAppearance.BorderSize = 2
		b.Text = txt
		b.Font = CL_font 7.0
		b.TextImageRelation = (dotNetClass "System.Windows.Forms.TextImageRelation").ImageAboveText
		b.Padding = dotNetObject "System.Windows.Forms.Padding" 0
	),

	/* ---------- раскладка ---------- */

	-- элементы в мире, обрезанные по полу: #(#(точки, направление, z, площадь элемента), ...)
	fn layPieces regions cfg ang origin L W Lmax Wmax minShift gapH shift = (
		local allPts = #()
		for r in regions do join allPts r[1]
		local loc = for p in allPts collect (rot2 (p - origin) (-ang))
		local bb = bbox2 loc
		local m = amax (amax L W) (amax Lmax Wmax)
		bb = #(bb[1] - m - shift.x, bb[2] - m - shift.y, bb[3] + m - shift.x, bb[4] + m - shift.y)
		local raw = genLocal bb cfg L W Lmax Wmax minShift
		local out = #()
		for q in raw do (
			local wp = for p in q[1] collect ((rot2 (p + shift) ang) + origin)
			local full = area2 wp
			if gapH > 0 do wp = offsetIn wp gapH
			local wb = bbox2 wp
			for r in regions where boxHit wb r[3] do (
				local c = clipConvex r[1] wp
				if c.count >= 3 do (
					c = cleanPoly c (mm 0.01)
					if c.count >= 3 do (
						local a = area2 c
						if a > (mm 0.5) * (mm 0.5) do append out #(c, q[2] + ang, r[2], full, a, (q.count >= 3 and q[3] == true), r[4])
					)
				)
			)
		)
		out
	),

	-- оценка раскроя: чем больше узких обрезков, тем хуже
	fn sliverScore pieces = (
		local s = 0.0
		for p in pieces do (
			local f = p[5] / p[4]
			if f < 0.33 do s += 1.0 + (0.33 - f) * 3.0
		)
		s
	),

	/* ---------- построение объекта ---------- */

	fn buildNode recs T ch cfg nm = (
		local node = undefined
		undo on (
			node = Editable_Mesh()
			convertToPoly node
			node.name = uniqueName nm
		)
		local okBuild = false
		local err = ""
		undo off (
			with redraw off (
			try (
				local uvs = #()
				local idFaces = for i = 1 to ((amax 1 cfg.ids) + 1) collect #{}
				local tex = mm cfg.tex
				for r in recs do (
					local pts = r[1]
					local n = pts.count
					local z0 = r[3]
					local zt = z0 + T
					local c = ch
					local top = pts
					if c > 0 do (
						top = offsetIn pts c
						if not (insetOk pts top c) do (c = 0.0; top = pts)
					)
					local zm = zt - c
					local id = if cfg.insID and r.count >= 6 and r[6] == true then ((amax 1 cfg.ids) + 1) else if cfg.ids > 1 then (random 1 cfg.ids) else 1
					local du = if cfg.randUV then (random 0.0 1.0) else 0.0
					local dv = if cfg.randUV then (random 0.0 1.0) else 0.0
					local dir = r[2]
					local tm = if r.count >= 7 then r[7] else (matrix3 1)
					local b = for p in pts collect (polyop.createVert node ([p.x, p.y, z0] * tm))
					local mid = if c > 0 then (for p in pts collect (polyop.createVert node ([p.x, p.y, zm] * tm))) else b
					local tv = for p in top collect (polyop.createVert node ([p.x, p.y, zt] * tm))
					local all = #()
					join all b
					if c > 0 do join all mid
					join all tv
					local srcPts = #()
					join srcPts pts
					if c > 0 do join srcPts pts
					join srcPts top
					for k = 1 to all.count do (
						local q = rot2 srcPts[k] (-dir)
						uvs[all[k]] = [q.x / tex + du, q.y / tex + dv, 0.0]
					)
					local faces = #()
					append faces (polyop.createPolygon node (for i = n to 1 by -1 collect b[i]))
					for i = 1 to n do (
						local i2 = if i == n then 1 else i + 1
						if c > 0 then (
							append faces (polyop.createPolygon node #(b[i], b[i2], mid[i2], mid[i]))
							append faces (polyop.createPolygon node #(mid[i], mid[i2], tv[i2], tv[i]))
						)
						else append faces (polyop.createPolygon node #(b[i], b[i2], tv[i2], tv[i]))
					)
					append faces (polyop.createPolygon node tv)
					local ba = idFaces[id]
					for f in faces where f != undefined do ba[f] = true
					idFaces[id] = ba
				)
				for i = 1 to idFaces.count where not idFaces[i].isEmpty do polyop.setFaceMatID node idFaces[i] i
				local nf = polyop.getNumFaces node
				local nv = polyop.getNumVerts node
				polyop.setFaceSmoothGroup node #all 0
				polyop.setMapSupport node 1 true
				polyop.setNumMapVerts node 1 nv
				polyop.setNumMapFaces node 1 nf
				for i = 1 to nv do polyop.setMapVert node 1 i (if uvs[i] != undefined then uvs[i] else [0, 0, 0])
				for f = 1 to nf do polyop.setMapFace node 1 f (polyop.getFaceVerts node f)
				node.pivot = node.center
				okBuild = true
			)
			catch (err = getCurrentException())
			)
		)
		-- построение упало: убрать недостроенный объект
		if not okBuild do (
			try (delete node) catch ()
			throw ("Построение: " + err)
		)
		node
	),

	-- главный вызов: контуры пола + настройки -> #(объект, объект затирки или undefined)
	fn run loops cfg = (
		lastErr = ""
		notes = #()
		if loops.count == 0 do (lastErr = "Не найдена поверхность: выдели пол или стену (объект, полигоны Editable Poly или замкнутый сплайн)."; return undefined)
		seed cfg.seed
		local L = mm cfg.L
		local W = if cfg.layout == #pythagor or cfg.layout == #octagon then (mm cfg.ins) else (mm cfg.W)
		local Lmax = mm (amax cfg.L cfg.Lmax)
		local Wmax = mm (amax cfg.W cfg.Wmax)
		if not cfg.rnd do (Lmax = L; Wmax = W)
		local minShift = mm cfg.minShift
		local T = mm cfg.T
		local gapH = (mm cfg.gap) * 0.5
		local ch = amin (mm cfg.chamfer) (T * 0.5)
		local fw = mm cfg.fromWalls
		if L <= 0 or W <= 0 or T <= 0 do (lastErr = "Длина, ширина и толщина должны быть больше нуля."; return undefined)
		-- поверхности: старый формат (только точки) - это пол
		local items = for lp in loops where lp.count > 0 collect (if classOf lp[1] == Point3 then #(lp, [0, 0, 1]) else lp)
		-- контуры в своей плоскости: #(контур 2D, уровень, рамка, нормаль)
		local regs = #()
		for it in items do (
			local tm = frameOf it[2]
			local inv = inverse tm
			local loc = for p in it[1] collect (p * inv)
			local lv = 0.0
			for p in loc do lv += p.z
			lv /= loc.count
			append regs #(cleanPoly (ccw (for p in loc collect (flat p))) (mm 0.01), lv, tm, normalize it[2])
		)
		-- группы по плоскости: #(нормаль, #(#(контур, уровень, габарит, рамка), ...))
		local groups = #()
		local holes = 0
		for i = 1 to regs.count where regs[i][1].count >= 3 do (
			local isHole = false
			for j = 1 to regs.count where j != i and regs[j][1].count >= 3 and not isHole do (
				if (dot regs[i][4] regs[j][4]) > 0.98 and (abs (regs[i][2] - regs[j][2])) < (mm 5.0) and (abs (area2 regs[j][1])) > (abs (area2 regs[i][1])) and (inPoly regs[i][1][1] regs[j][1]) do isHole = true
			)
			if isHole then holes += 1
			else (
				local pts = regs[i][1]
				if fw > 0 do (
					local ins = offsetIn pts fw
					if insetOk pts ins fw then pts = ins else append notes "Отступ от стен слишком большой для одного из контуров, пропущен."
				)
				local g = 0
				for k = 1 to groups.count while g == 0 do (if (dot groups[k][1] regs[i][4]) > 0.98 do g = k)
				if g == 0 do (append groups #(regs[i][4], #()); g = groups.count)
				append groups[g][2] #(pts, regs[i][2], bbox2 pts, regs[i][3])
			)
		)
		if holes > 0 do append notes ("Отверстий в поверхности: " + (holes as string) + ". В этой версии они не вырезаются, плитка ляжет поверх.")
		if groups.count == 0 do (lastErr = "Контур поверхности не найден."; return undefined)
		if cfg.smart and cfg.rnd do append notes "Умный раскрой работает только при фиксированном размере."
		local ang = (baseAngle cfg) + cfg.rot
		local recs = #()
		local allOuter = #()
		for grp in groups do (
			local outer = grp[2]
			join allOuter outer
			local allPts = #()
			for r in outer do join allPts r[1]
			local b = bbox2 allPts
			local origin = [b[1], b[2], 0.0] + (rot2 [(mm cfg.offX), (mm cfg.offY), 0.0] ang)
			local shift = [0.0, 0.0, 0.0]
			-- умный раскрой: перебор сдвигов внутри периода узора
			if cfg.smart and not cfg.rnd do (
				local per = period cfg L W
				local best = 1e30
				local nTry = 6
				for ix = 0 to nTry - 1 do for iy = 0 to nTry - 1 do (
					local sh = [per.x * ix / nTry, per.y * iy / nTry, 0.0]
					local sc = sliverScore (layPieces outer cfg ang origin L W Lmax Wmax minShift 0.0 sh)
					if sc < best - 1e-6 do (best = sc; shift = sh)
				)
			)
			join recs (layPieces outer cfg ang origin L W Lmax Wmax minShift gapH shift)
		)
		if recs.count == 0 do (lastErr = "Раскладка пустая: проверь размеры и отступ от стен."; return undefined)
		local node = buildNode recs T ch cfg (prefix + "_" + cfg.kind)
		setUserProp node (prefix + "_layout") (cfg.layout as string)
		local gnode = undefined
		if cfg.grout do (
			local gT = T - (amax (mm cfg.groutDepth) ch)
			if gT > 0 do (
				local grecs = for r in allOuter collect #(r[1], 0.0, r[2], 1.0, 1.0, false, r[4])
				local gcfg = copy cfg
				gcfg.ids = 1
				gcfg.randUV = false
				gnode = buildNode grecs gT 0.0 gcfg (prefix + "_" + cfg.kind + "_GROUT")
			)
		)
		#(node, gnode)
	),

	/* ---------- живой пол: настройки и контур хранятся в самом объекте ---------- */

	fn propKey k = (prefix + "_" + k),
	-- свойство объекта; объекты из ранних версий хранили его с приставкой PLUG_
	fn getMeta node k = (
		local v = getUserProp node (prefix + "_" + k)
		if v == undefined do v = getUserProp node ("PLUG_" + k)
		v
	),
	fn cfgKeys = (#(#kind, #layout, #L, #W, #rnd, #Lmax, #Wmax, #minShift, #T, #gap, #chamfer, #stagger, #rot, #offX, #offY, #fromWalls, #ang, #ins, #insID, #smart, #ids, #tex, #randUV, #grout, #groutDepth, #seed)),

	fn serCfg cfg = (
		local s = ""
		for k in (cfgKeys()) do (
			local v = getProperty cfg k
			local vs = if isKindOf v Name then ("#" + (v as string)) else if isKindOf v Float then (formattedPrint v format:".4f") else (v as string)
			s += (k as string) + ":" + vs + ";"
		)
		s
	),

	fn parseCfg s = (
		local c = LayoutCfg()
		if s == undefined do return c
		for part in (filterString (s as string) ";") do (
			local i = findString part ":"
			if i != undefined do (
				local k = (substring part 1 (i - 1)) as name
				local vs = substring part (i + 1) -1
				if isProperty c k do (
					local d = getProperty c k
					local v = case of (
						(isKindOf d String): vs
						(isKindOf d Name): ((substring vs 2 -1) as name)
						(isKindOf d BooleanClass): (vs == "true")
						(isKindOf d Integer): (vs as integer)
						default: (vs as float)
					)
					if v != undefined do setProperty c k v
				)
			)
		)
		c
	),

	fn serLoops loops = (
		local ss = stringStream ""
		for lp in loops do (
			local pts = if classOf lp[1] == Point3 then lp else lp[1]
			local n = if classOf lp[1] == Point3 then [0, 0, 1] else lp[2]
			format "N%,%,%/" (formattedPrint n.x format:".6f") (formattedPrint n.y format:".6f") (formattedPrint n.z format:".6f") to:ss
			for p in pts do format "%,%,%/" (formattedPrint p.x format:".4f") (formattedPrint p.y format:".4f") (formattedPrint p.z format:".4f") to:ss
			format "|" to:ss
		)
		ss as string
	),

	fn parseLoops s = (
		local out = #()
		if s == undefined do return out
		for part in (filterString (s as string) "|") do (
			local lp = #()
			local n = [0, 0, 1]
			for q in (filterString part "/") do (
				local isN = (q.count > 0 and q[1] == "N")
				local c = filterString (if isN then (substring q 2 -1) else q) ","
				if c.count == 3 do (
					local p = [(c[1] as float), (c[2] as float), (c[3] as float)]
					if isN then n = p else append lp p
				)
			)
			if lp.count >= 3 do append out #(lp, n)
		)
		out
	),

	fn isResult node kind = (isValidNode node and ((getMeta node "kind") as string) == kind),

	-- #(настройки, контуры, имя пола)
	fn readMeta node = (
		#(parseCfg (getMeta node "cfg"), parseLoops (getMeta node "loops"), ((getMeta node "floor") as string))
	),

	fn storeMeta node loops cfg floorName = (
		setUserProp node (propKey "kind") cfg.kind
		setUserProp node (propKey "cfg") (serCfg cfg)
		setUserProp node (propKey "loops") (serLoops loops)
		setUserProp node (propKey "floor") floorName
	),

	-- геометрию nw переносим в old: имя, материал, слой и модификаторы old остаются
	fn swapGeom old nw = (
		old.baseObject = nw.baseObject
		old.transform = nw.transform
		old.objectOffsetPos = nw.objectOffsetPos
		old.objectOffsetRot = nw.objectOffsetRot
		old.objectOffsetScale = nw.objectOffsetScale
		delete nw
	),

	fn groutOf node = (
		local h = getMeta node "grout"
		if h == undefined or (h as string) == "" then undefined
		else (
			local n = maxOps.getNodeByHandle ((h as string) as integer)
			if isValidNode n then n else undefined
		)
	),

	-- построить или перестроить живой пол. node - уже созданный пол или undefined. Возвращает узел или undefined
	fn live node loops cfg floorName = (
		local oldG = if isValidNode node then (groutOf node) else undefined
		local res = run loops cfg
		if res == undefined do return undefined
		local main = res[1]
		local gr = res[2]
		if isValidNode node do (
			swapGeom node main
			main = node
		)
		if gr != undefined and oldG != undefined do (swapGeom oldG gr; gr = oldG)
		if gr == undefined and oldG != undefined do delete oldG
		setUserProp main (propKey "grout") (if gr != undefined then (gr.handle as string) else "")
		storeMeta main loops cfg floorName
		main
	)
)
LAYOUT_CORE = LayoutCore()
