/*
CreativeLaunch - лаунчер скриптов для 3ds Max            v1.13
3ds Max 2022-2027

Панель со всеми скриптами из папки scripts рядом с папкой CreativeLaunch.
Пристыковывается к краю экрана (по умолчанию справа), её можно перетащить или отстыковать.

Каталог собирается сам: каждая папка scripts\ИМЯ с файлом ИМЯ.ms - это карточка.
Название, подпись, категорию и иконку можно задать в scripts\ИМЯ\script.ini:
  title=ZAPIL
  subtitle=Усовка 45° в один клик
  category=Моделинг
  main=ZAPIL.ms
  icon=icon.png
  order=10

Клик по карточке - открыть скрипт. Звезда - в избранное.
Настройки (избранное, категория) хранятся в папке настроек Max: CreativeLaunch.ini.

Переносимость: папка с лаунчером может лежать где угодно (флешка, другой диск, другой компьютер).
Все пути считаются от этого файла: scripts лежит рядом с папкой CreativeLaunch.
При каждом запуске лаунчер запоминает своё место и сам создаёт команду «CreativeLaunch»
(Customize -> Customize User Interface, категория CreativeLaunch) - её можно вынести кнопкой
на панель или повесить на клавишу. Перенесли папку - достаточно один раз запустить лаунчер из нового места.
*/

global CL, CL_dlg
global CL_onCardClick, CL_onStarClick, CL_onCardEnter, CL_onCardLeave, CL_onCatClick, CL_onSearch, CL_onRefresh, CL_onHelp, CL_onStatus, CL_onUpdate, CL_cardOf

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

try (cui.UnRegisterDialogBar CL_dlg) catch ()
try (destroyDialog CL_dlg) catch ()

-- цвета темы: потом добавим светлую, подстраивающуюся под систему
struct CLTheme (name, bg, panel, card, cardHover, input, text, sub, accent, accentText, line, star)

struct CLItem (id, title, subtitle, category, main, icon, dir, order = 100)

struct CLCore
(
	version = "1.29",
	updateIniUrl = "https://raw.githubusercontent.com/ShockArtur/CreativeLaunch/main/version.ini",
	remoteVersion = "",
	remoteZipUrl = "",
	btnUpdate = undefined,
	updWc = undefined,
	updTmpIni = "",
	updTicks = 0,
	updStarted = false,
	root = "",
	scriptsDir = "",
	iniPath = "",
	theme = undefined,
	items = #(),
	favs = #(),
	cat = "Все",
	query = "",
	ui = undefined,      -- #(корень, карточки, категории, поиск, статус, Обновить, ?, нижняя панель)
	icons = #(),         -- картинки иконок по номеру скрипта в items
	cardErr = "",        -- текст последней ошибки построения карточки

	fn col c a:255 = ((dotNetClass "System.Drawing.Color").FromArgb a (c.r as integer) (c.g as integer) (c.b as integer)),
	fn pt x y = (dotNetObject "System.Drawing.Point" (x as integer) (y as integer)),
	fn sz w h = (dotNetObject "System.Drawing.Size" (w as integer) (h as integer)),
	-- всё, что получают элементы окна (шрифты, картинки, области), держим в глобальных переменных
	fn keep o slot:"" = (CL_hold o slot:slot),
	fn font s bold:false = (CL_font s bold:bold),

	fn warmTheme = (
		CLTheme name:"warm" \
			bg:(color 36 31 27) panel:(color 44 38 33) card:(color 54 46 40) cardHover:(color 68 57 48) \
			input:(color 28 24 21) text:(color 238 228 214) sub:(color 168 152 136) \
			accent:(color 224 138 74) accentText:(color 30 22 16) line:(color 74 63 54) star:(color 240 178 92)
	),

	/* ---------- каталог ---------- */

	fn readManifest f = (
		local d = #()
		if doesFileExist f do (
			local lines = (dotNetClass "System.IO.File").ReadAllLines f
			for l in lines do (
				local i = findString l "="
				if i != undefined and i > 1 do append d #(trimRight (trimLeft (substring l 1 (i - 1))), trimRight (trimLeft (substring l (i + 1) -1)))
			)
		)
		d
	),
	fn mget d k def = (
		local v = def
		for p in d where (toLower p[1]) == k do v = p[2]
		v
	),

	fn scan = (
		items = #()
		icons = #()
		if not (doesFileExist scriptsDir) do return items
		for d in (getDirectories (scriptsDir + "*")) do (
			local id = filenameFromPath (trimRight d "\\")
			if id.count > 0 and id[1] != "_" and id[1] != "." do (
				local m = readManifest (d + "script.ini")
				local main = d + (mget m "main" (id + ".ms"))
				if doesFileExist main do (
					local it = CLItem id:id dir:d main:main \
						title:(mget m "title" (substituteString id "_" " ")) \
						subtitle:(mget m "subtitle" "") \
						category:(mget m "category" "Разное") \
						icon:(d + (mget m "icon" "icon.png")) \
						order:((mget m "order" "100") as integer)
					if it.order == undefined do it.order = 100
					append items it
				)
			)
		)
		-- по порядку, потом по названию
		fn cmpItems a b = (if a.order != b.order then (a.order - b.order) else (stricmp a.title b.title))
		qsort items cmpItems
		items
	),

	fn categories = (
		local cs = #("Все", "Избранное")
		for it in items where (findItem cs it.category) == 0 do append cs it.category
		cs
	),

	fn loadSettings = (
		favs = filterString (getINISetting iniPath "CreativeLaunch" "favorites") ";"
		local c = getINISetting iniPath "CreativeLaunch" "category"
		if c != "" do cat = c
	),
	fn saveSettings = (
		local s = ""
		for f in favs do s += f + ";"
		setINISetting iniPath "CreativeLaunch" "favorites" s
		setINISetting iniPath "CreativeLaunch" "category" cat
	),
	fn isFav id = ((findItem favs id) > 0),
	fn toggleFav id = (
		local i = findItem favs id
		if i > 0 then deleteItem favs i else append favs id
		saveSettings()
	),

	fn findById id = (
		local r = undefined
		for it in items where it.id == id and r == undefined do r = it
		r
	),

	fn visible = (
		local q = toLower query
		for it in items where (
			(cat == "Все" or (cat == "Избранное" and (isFav it.id)) or it.category == cat) and
			(q == "" or (findString (toLower (it.title + " " + it.subtitle + " " + it.id)) q) != undefined)
		) collect it
	),

	fn run id = (
		local it = findById id
		if it == undefined do return false
		try (fileIn it.main; true)
		catch (
			local e = getCurrentException()
			try (setClipboardText e) catch ()
			messageBox ("Не удалось открыть " + it.title + ":\n" + e) title:"CreativeLaunch"
			false
		)
	),

	/* ---------- картинки ---------- */

	fn loadImg f = (
		if f == undefined or not (doesFileExist f) do return undefined
		try (
			local bytes = (dotNetClass "System.IO.File").ReadAllBytes f
			local ms = dotNetObject "System.IO.MemoryStream" bytes
			local img = (dotNetClass "System.Drawing.Image").FromStream ms
			local bmp = keep (dotNetObject "System.Drawing.Bitmap" img)
			img.Dispose()
			ms.Dispose()
			bmp
		)
		catch undefined
	),

	-- значок из первых букв, если у скрипта нет icon.png
	fn letterIcon txt = (
		local bmp = keep (dotNetObject "System.Drawing.Bitmap" 88 88)
		local g = (dotNetClass "System.Drawing.Graphics").FromImage bmp
		try (
			g.Clear (col theme.line)
			CL_text g (toUpper (substring txt 1 2)) (font 26 bold:true) 0 0 88 88 (col theme.accent) align:#center
		)
		catch ()
		g.Dispose()
		bmp
	),

	-- иконки читаются один раз; испорченная картинка читается заново
	fn iconOf it = (
		local i = findItem items it
		if i == 0 do return (letterIcon it.title)
		if icons[i] != undefined do (try (icons[i].Width) catch (icons[i] = undefined))
		if icons[i] == undefined do (
			local img = loadImg it.icon
			icons[i] = if img != undefined then img else (letterIcon it.title)
		)
		icons[i]
	),

	fn roundRegion w h r = (
		local gp = dotNetObject "System.Drawing.Drawing2D.GraphicsPath"
		local d = r * 2
		gp.AddArc 0 0 d d 180.0 90.0
		gp.AddArc (w - d - 1) 0 d d 270.0 90.0
		gp.AddArc (w - d - 1) (h - d - 1) d d 0.0 90.0
		gp.AddArc 0 (h - d - 1) d d 90.0 90.0
		gp.CloseFigure()
		local rg = dotNetObject "System.Drawing.Region" gp
		gp.Dispose()
		rg
	),

	/* ---------- интерфейс ----------
	   Весь текст - обычные надписи окна (Label), они рисуются через GDI.
	   Рисование текста в картинку через GDI+ в 3ds Max 2026 ненадёжно, поэтому его здесь нет. */

	fn mkLabel txt fsz x y w h fore bold:false = (
		local l = dotNetObject "System.Windows.Forms.Label"
		l.UseCompatibleTextRendering = false
		l.Text = txt
		l.Font = font fsz bold:bold
		l.ForeColor = col fore
		l.BackColor = (dotNetClass "System.Drawing.Color").Transparent
		l.AutoSize = false
		l.Location = pt x y
		l.Size = sz w h
		l.AutoEllipsis = false
		l
	),

	fn cardWidth = (
		local fl = ui[2]
		local w = fl.ClientSize.Width - (dotNetClass "System.Windows.Forms.SystemInformation").VerticalScrollBarWidth - 4
		local cols = if w > 460 then 2 else 1
		amax 160 ((w / cols) - 12)
	),

	-- карточка: панель со скруглением, внутри иконка, название, подпись и звезда.
	-- элементы карточки: 0 - иконка, 1 - название, 2 - подпись, 3 - звезда

	fn setHover c hov = (
		local bc = col (if hov then theme.cardHover else theme.card)
		c.BackColor = bc
		for i = 0 to c.Controls.Count - 1 do (local ch = c.Controls.Item[i]; ch.BackColor = bc)
	),

	fn setStar c id = (
		local fav = isFav id
		local st = c.Controls.Item[3]
		st.Text = if fav then "★" else "☆"
		st.ForeColor = col (if fav then theme.star else theme.sub)
	),

	-- размеры элементов под ширину карточки
	fn layoutCard c w = (
		c.Size = sz w 66
		c.Region = keep (roundRegion w 66 9) slot:("rgn_" + (c.Tag as string))
		local lt = c.Controls.Item[1]
		local ls = c.Controls.Item[2]
		local st = c.Controls.Item[3]
		lt.Size = sz (amax 20 (w - 64 - 40)) 24
		ls.Size = sz (amax 20 (w - 65 - 12)) 20
		st.Location = pt (w - 36) 4
	),

	fn makeCard it w = (
		local Cur = dotNetClass "System.Windows.Forms.Cursors"
		local c = dotNetObject "System.Windows.Forms.Panel"
		c.Name = "card"
		c.Tag = it.id
		c.Margin = dotNetObject "System.Windows.Forms.Padding" 8 4 4 4
		c.Cursor = Cur.Hand
		-- иконка
		local ic = dotNetObject "System.Windows.Forms.PictureBox"
		ic.Location = pt 10 10
		ic.Size = sz 46 46
		ic.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
		ic.Image = iconOf it
		c.Controls.Add ic
		-- название и подпись
		local lt = mkLabel it.title 10.5 64 9 100 24 theme.text bold:true
		lt.AutoEllipsis = true
		lt.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleLeft
		c.Controls.Add lt
		local ls = mkLabel it.subtitle 8.5 65 34 100 20 theme.sub
		ls.AutoEllipsis = true
		c.Controls.Add ls
		-- звезда
		local st = mkLabel "☆" 13 0 4 30 28 theme.sub
		st.Name = "star"
		st.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleCenter
		c.Controls.Add st
		for i = 0 to c.Controls.Count - 1 do (
			local ch = c.Controls.Item[i]
			ch.Tag = it.id
			ch.Cursor = Cur.Hand
		)
		layoutCard c w
		setStar c it.id
		setHover c false
		-- события: у панели и у всех её элементов
		dotNet.addEventHandler c "MouseEnter" CL_onCardEnter
		dotNet.addEventHandler c "MouseLeave" CL_onCardLeave
		dotNet.addEventHandler c "MouseClick" CL_onCardClick
		for i = 0 to c.Controls.Count - 1 do (
			local ch = c.Controls.Item[i]
			dotNet.addEventHandler ch "MouseEnter" CL_onCardEnter
			dotNet.addEventHandler ch "MouseLeave" CL_onCardLeave
			dotNet.addEventHandler ch "MouseClick" (if i == 3 then CL_onStarClick else CL_onCardClick)
			dotNet.setLifetimeControl ch #dotnet
		)
		dotNet.setLifetimeControl c #dotnet
		c
	),

	fn statusText = (
		if cardErr != "" then ("Ошибка: " + cardErr) else ("Скриптов: " + (items.count as string) + "   ·   избранных: " + (favs.count as string))
	),

	fn rebuildCats = (
		local cb = ui[3]
		cb.SuspendLayout()
		cb.Controls.Clear()
		for c in (categories()) do (
			local b = dotNetObject "System.Windows.Forms.Label"
			b.UseCompatibleTextRendering = false
			b.Text = c
			b.Tag = c
			b.AutoSize = true
			b.Font = font 9 bold:(c == cat)
			b.Padding = dotNetObject "System.Windows.Forms.Padding" 9 4 9 5
			b.Margin = dotNetObject "System.Windows.Forms.Padding" 0 0 4 4
			b.ForeColor = col (if c == cat then theme.accentText else theme.text)
			b.BackColor = col (if c == cat then theme.accent else theme.card)
			b.Cursor = (dotNetClass "System.Windows.Forms.Cursors").Hand
			dotNet.addEventHandler b "Click" CL_onCatClick
			dotNet.setLifetimeControl b #dotnet
			cb.Controls.Add b
		)
		cb.ResumeLayout()
	),

	fn rebuildCards = (
		local fl = ui[2]
		fl.SuspendLayout()
		fl.Controls.Clear()
		local vis = visible()
		local w = cardWidth()
		cardErr = ""
		-- карточка строится до двух раз: если первая попытка упала (бывает на первом создании
		-- шрифта или надписи), недостроенная карточка убирается и строится заново
		for it in vis do (
			local ok2 = false
			for attempt = 1 to 2 while not ok2 do (
				try (
					fl.Controls.Add (makeCard it w)
					ok2 = true
				)
				catch (
					local e = getCurrentException()
					format "CreativeLaunch карточка % (попытка %): %\n" it.id attempt e
					for k = fl.Controls.Count - 1 to 0 by -1 do (
						local c = fl.Controls.Item[k]
						if c.Name == "card" and (c.Tag as string) == it.id do (fl.Controls.RemoveAt k; try (c.Dispose()) catch ())
					)
					if attempt == 2 do cardErr = it.id + ": " + e
				)
			)
		)
		-- подчищаем всё, что не карточка (остатки упавшей попытки, например одинокая иконка)
		for k = fl.Controls.Count - 1 to 0 by -1 do (
			local c = fl.Controls.Item[k]
			if c.Name != "card" do (fl.Controls.RemoveAt k; try (c.Dispose()) catch ())
		)
		if vis.count == 0 do (
			local msg = if items.count == 0 then ("Скриптов не найдено в\n" + scriptsDir) else if cat == "Избранное" then "Пока пусто. Нажми ☆ на карточке,\nчтобы добавить скрипт в избранное." else "Ничего не найдено"
			local l = mkLabel msg 9 0 0 w 60 theme.sub
			l.Margin = dotNetObject "System.Windows.Forms.Padding" 12 16 4 4
			fl.Controls.Add l
		)
		fl.ResumeLayout()
		ui[5].Text = statusText()
	),

	fn refreshAll = (
		scan()
		rebuildCats()
		rebuildCards()
	),

	-- подогнать ширину карточек под ширину панели
	fn relayout = (
		if ui == undefined do return undefined
		local fl = ui[2]
		local w = cardWidth()
		for i = 0 to fl.Controls.Count - 1 do (
			local c = fl.Controls.Item[i]
			if c.Name == "card" and c.Width != w do layoutCard c w
		)
	),

	fn compareVersions v1 v2 = (
		local p1 = filterString (v1 as string) "."
		local p2 = filterString (v2 as string) "."
		local n = amax p1.count p2.count
		for i = 1 to n do (
			local a = if i <= p1.count then (try(p1[i] as integer)catch(0)) else 0
			local b = if i <= p2.count then (try(p2[i] as integer)catch(0)) else 0
			if a == undefined do a = 0
			if b == undefined do b = 0
			if a > b do return 1
			if a < b do return -1
		)
		0
	),

	fn stopUpdateCheck = (
		try (if updWc != undefined do (if updWc.IsBusy do updWc.CancelAsync(); updWc.Dispose())) catch ()
		updWc = undefined
		updStarted = false
		updTicks = 0
		try (if CL_dlg != undefined and CL_dlg.isDisplayed do CL_dlg.tmUpd.active = false) catch ()
	),

	fn startUpdateCheckAsync = (
		if (findString updateIniUrl "USER/REPO") != undefined do return false
		this.stopUpdateCheck()
		try (
			local spm = dotNetClass "System.Net.ServicePointManager"
			local spt = dotNetClass "System.Net.SecurityProtocolType"
			spm.SecurityProtocol = spt.Tls12
			updWc = dotNetObject "System.Net.WebClient"
			updWc.Encoding = (dotNetClass "System.Text.Encoding").UTF8
			updTmpIni = (getDir #temp) + "\\CL_version_check.ini"
			try(if doesFileExist updTmpIni do deleteFile updTmpIni)catch()
			updTicks = 0
			updStarted = true
			updWc.DownloadFileAsync (dotNetObject "System.Uri" updateIniUrl) updTmpIni
			return true
		) catch (
			this.stopUpdateCheck()
		)
		false
	),

	fn pollUpdateCheck = (
		if not updStarted do (
			this.startUpdateCheckAsync()
			return()
		)
		updTicks += 1
		if updWc == undefined do (
			this.stopUpdateCheck()
			return()
		)
		if updWc.IsBusy then (
			if updTicks >= 16 do this.stopUpdateCheck()
			return()
		)
		try (
			if doesFileExist updTmpIni do (
				local rVer = getINISetting updTmpIni "CreativeLaunch" "version"
				local rZip = getINISetting updTmpIni "CreativeLaunch" "zip_url"
				try(deleteFile updTmpIni)catch()
				if rVer != "" and rZip != "" and (this.compareVersions rVer version) > 0 do (
					remoteVersion = rVer
					remoteZipUrl = rZip
					if btnUpdate != undefined do (
						btnUpdate.Text = "Обновить v" + rVer
						btnUpdate.Visible = true
					)
				)
			)
		) catch ()
		this.stopUpdateCheck()
	),

	fn checkForUpdates = (
		this.startUpdateCheckAsync()
		try (if CL_dlg != undefined and CL_dlg.isDisplayed do CL_dlg.tmUpd.active = true) catch ()
	),

	fn applyUpdate = (
		if remoteZipUrl == "" do return false
		if not (queryBox ("Скачать и установить обновление CreativeLaunch v" + remoteVersion + "?\n\nВаши настройки (Избранное) сохранятся.") title:"Обновление CreativeLaunch") do return false
		try (
			local spm = dotNetClass "System.Net.ServicePointManager"
			local spt = dotNetClass "System.Net.SecurityProtocolType"
			spm.SecurityProtocol = spt.Tls12
			local wc = dotNetObject "System.Net.WebClient"
			local tmpZip = (getDir #temp) + "\\CL_update.zip"
			local tmpDir = (getDir #temp) + "\\CL_update_dir"
			wc.DownloadFile remoteZipUrl tmpZip
			wc.Dispose()
			local rootDir = pathConfig.removePathLeaf (trimRight root "\\")
			local psCmd = "powershell -NoProfile -ExecutionPolicy Bypass -Command \"if (Test-Path '" + tmpDir + "') { Remove-Item '" + tmpDir + "' -Recurse -Force }; Expand-Archive -Path '" + tmpZip + "' -DestinationPath '" + tmpDir + "' -Force; Copy-Item -Path '" + tmpDir + "\\*' -Destination '" + rootDir + "' -Recurse -Force; Remove-Item '" + tmpDir + "','" + tmpZip + "' -Recurse -Force\""
			HiddenDOSCommand psCmd startpath:rootDir
			messageBox ("Обновление v" + remoteVersion + " установлено! Панель будет перезапущена.") title:"CreativeLaunch"
			fileIn (root + "CreativeLaunch.ms")
			true
		) catch (
			messageBox ("Не удалось установить обновление:\n" + (getCurrentException())) title:"CreativeLaunch"
			false
		)
	),

	fn buildUI rootCtl = (
		local Dock = dotNetClass "System.Windows.Forms.DockStyle"
		rootCtl.BackColor = col theme.bg
		-- шапка
		local head = dotNetObject "System.Windows.Forms.Panel"
		head.Dock = Dock.Top
		head.Height = 60
		head.BackColor = col theme.panel
		local logo = dotNetObject "System.Windows.Forms.PictureBox"
		logo.Location = pt 12 11
		logo.Size = sz 38 38
		logo.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
		local li = loadImg (root + "logo.png")
		if li != undefined do logo.Image = li
		head.Controls.Add logo
		head.Controls.Add (mkLabel "CreativeLaunch" 13 58 8 220 26 theme.text bold:true)
		head.Controls.Add (mkLabel ("скрипты для 3ds Max  ·  v" + version) 8.5 60 34 220 18 theme.sub)
		-- поиск
		local sp = dotNetObject "System.Windows.Forms.Panel"
		sp.Dock = Dock.Top
		sp.Height = 44
		sp.Padding = dotNetObject "System.Windows.Forms.Padding" 10 10 10 4
		sp.BackColor = col theme.bg
		local tb = dotNetObject "System.Windows.Forms.TextBox"
		tb.Dock = Dock.Fill
		tb.Font = font 10.5
		tb.BackColor = col theme.input
		tb.ForeColor = col theme.text
		tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").FixedSingle
		try (tb.PlaceholderText = "Найти скрипт") catch ()
		dotNet.addEventHandler tb "TextChanged" CL_onSearch
		dotNet.setLifetimeControl tb #dotnet
		sp.Controls.Add tb
		-- категории
		local cb = dotNetObject "System.Windows.Forms.FlowLayoutPanel"
		cb.Dock = Dock.Top
		cb.Height = 40
		cb.Padding = dotNetObject "System.Windows.Forms.Padding" 10 6 6 0
		cb.BackColor = col theme.bg
		cb.WrapContents = true
		cb.AutoSize = true
		cb.AutoSizeMode = (dotNetClass "System.Windows.Forms.AutoSizeMode").GrowAndShrink
		-- нижняя строка
		local bot = dotNetObject "System.Windows.Forms.Panel"
		bot.Dock = Dock.Bottom
		bot.Height = 34
		bot.BackColor = col theme.panel
		local st = mkLabel "" 8.5 12 9 200 18 theme.sub
		dotNet.addEventHandler st "Click" CL_onStatus
		dotNet.setLifetimeControl st #dotnet
		bot.Controls.Add st
		local Anc = dotNetClass "System.Windows.Forms.AnchorStyles"
		local bRef = mkLabel "Обновить" 9 0 7 70 20 theme.text
		bRef.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleCenter
		bRef.Cursor = (dotNetClass "System.Windows.Forms.Cursors").Hand
		bRef.Anchor = dotNet.combineEnums Anc.Top Anc.Right
		local bHelp = mkLabel "?" 12 0 3 28 28 theme.text bold:true
		bHelp.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleCenter
		bHelp.Cursor = (dotNetClass "System.Windows.Forms.Cursors").Hand
		bHelp.Anchor = dotNet.combineEnums Anc.Top Anc.Right
		btnUpdate = mkLabel "Обновить" 8.5 0 6 88 22 theme.accentText bold:true
		btnUpdate.BackColor = col theme.accent
		btnUpdate.TextAlign = (dotNetClass "System.Drawing.ContentAlignment").MiddleCenter
		btnUpdate.Cursor = (dotNetClass "System.Windows.Forms.Cursors").Hand
		btnUpdate.Anchor = dotNet.combineEnums Anc.Top Anc.Right
		btnUpdate.Visible = false
		bot.Controls.Add btnUpdate
		dotNet.addEventHandler btnUpdate "Click" CL_onUpdate
		dotNet.setLifetimeControl btnUpdate #dotnet
		bot.Controls.Add bRef
		bot.Controls.Add bHelp
		dotNet.addEventHandler bRef "Click" CL_onRefresh
		dotNet.addEventHandler bHelp "Click" CL_onHelp
		dotNet.setLifetimeControl bRef #dotnet
		dotNet.setLifetimeControl bHelp #dotnet
		-- карточки
		local fl = dotNetObject "System.Windows.Forms.FlowLayoutPanel"
		fl.Dock = Dock.Fill
		fl.AutoScroll = true
		fl.WrapContents = true
		fl.Padding = dotNetObject "System.Windows.Forms.Padding" 2 6 2 6
		fl.BackColor = col theme.bg
		-- порядок важен: верхние панели добавляются снизу вверх, заполняющая - последней и наверх
		rootCtl.Controls.Add cb
		rootCtl.Controls.Add sp
		rootCtl.Controls.Add head
		rootCtl.Controls.Add bot
		rootCtl.Controls.Add fl
		fl.BringToFront()
		ui = #(rootCtl, fl, cb, tb, st, bRef, bHelp, bot)
		-- шрифты карточек создаём заранее, до первой карточки
		for f in #(#(10.5, true), #(8.5, false), #(13, false), #(9, false), #(9, true)) do (try ((font f[1] bold:f[2]).GetHeight()) catch ())
		refreshAll()
		-- фоновая проверка обновлений запускается таймером после отрисовки окна
	),

	-- кнопки внизу справа идут за шириной панели
	fn placeBottom = (
		if ui == undefined do return undefined
		local bot = ui[8]
		ui[6].Left = bot.Width - 108
		ui[7].Left = bot.Width - 36
		ui[5].Width = amax 60 (bot.Width - 130)
	)
)

/* ---------- обработчики событий .NET (должны быть глобальными функциями) ---------- */

-- карточка, к которой относится элемент (сама панель или её иконка/надпись)
fn CL_cardOf sender = (if sender.Name == "card" then sender else sender.Parent)

fn CL_onCardClick sender e = (
	local c = CL_cardOf sender
	if c != undefined do CL.run (c.Tag as string)
)

fn CL_onStarClick sender e = (
	local c = CL_cardOf sender
	if c == undefined do return undefined
	local id = c.Tag as string
	CL.toggleFav id
	if CL.cat == "Избранное" then CL.rebuildCards()
	else (
		CL.setStar c id
		CL.ui[5].Text = CL.statusText()
	)
)

fn CL_onCardEnter sender e = (
	local c = CL_cardOf sender
	if c != undefined do (try (CL.setHover c true) catch ())
)

-- уход мыши: подсветку снимаем, только если курсор действительно вышел за карточку
-- (переход с панели на её надпись тоже считается уходом)
fn CL_onCardLeave sender e = (
	local c = CL_cardOf sender
	if c == undefined do return undefined
	try (
		local p = c.PointToClient (dotNetClass "System.Windows.Forms.Cursor").Position
		if not (c.ClientRectangle.Contains p) do CL.setHover c false
	)
	catch ()
)

fn CL_onCatClick sender e = (
	CL.cat = sender.Tag as string
	CL.saveSettings()
	CL.rebuildCats()
	CL.rebuildCards()
)

fn CL_onSearch sender e = (
	CL.query = sender.Text
	CL.rebuildCards()
)

fn CL_onRefresh sender e = (
	local f = CL.root + "CreativeLaunch.ms"
	if doesFileExist f then fileIn f else CL.refreshAll()
)
fn CL_onUpdate sender e = (CL.applyUpdate())

-- клик по нижней строке: полный текст ошибки (его же можно скопировать из Listener, F11)
fn CL_onStatus sender e = (
	if CL.cardErr != "" do messageBox ("Ошибка карточки:\n\n" + CL.cardErr) title:"CreativeLaunch"
)

fn CL_onHelp sender e = (
	messageBox ("CreativeLaunch v" + CL.version + "\n\n" + \
		"• Клик по карточке — открыть скрипт; ☆ — добавить в избранное.\n" + \
		"• Поиск и категории сверху; «Обновить» — перечитать папку scripts.\n" + \
		"• Автообновление: при выходе новой версии на GitHub внизу появится оранжевая кнопка «Обновить».\n\n" + \
		"Скрипты: CAMERA BATCH, MARBLE TILES, WOOD PARKET, MOLDING, ZAPIL, PANORAMA LINK.\n\n" + \
		"Кнопка на панели: Customize -> Customize User Interface -> Toolbars -> категория CreativeLaunch.\n" + \
		"Панель пристыкована к краю экрана — потяните за заголовок, чтобы отстыковать.") title:"Справка — CreativeLaunch"
)

/* ---------- команда «CreativeLaunch» для панели и горячей клавиши ---------- */

-- значок кнопки: CreativeLaunch\icons\CreativeLaunch_16i/16a/24i/24a.bmp -> папка значков пользователя Max
fn CL_installIcons launcherDir = (
	local F = dotNetClass "System.IO.File"
	local src = launcherDir + "icons\\"
	local dst = (getDir #userIcons) + "\\"
	local copied = 0
	for nm in #("CreativeLaunch_16i.bmp", "CreativeLaunch_16a.bmp", "CreativeLaunch_24i.bmp", "CreativeLaunch_24a.bmp") do (
		if doesFileExist (src + nm) do (
			try (F.Copy (src + nm) (dst + nm) true; copied += 1) catch (format "CreativeLaunch: значок % не скопирован: %\n" nm (getCurrentException()))
		)
	)
	if copied > 0 do (try (colorMan.reInitIcons()) catch ())
	copied
)

-- создаёт (или обновляет) команду, если лаунчер запущен из нового места
fn CL_registerMacro launcherPath iniPath = (
	local known = getINISetting iniPath "Install" "path"
	if (stricmp known launcherPath) == 0 and (getINISetting iniPath "Install" "macro") == "3" do return false
	try (CL_installIcons (getFilenamePath launcherPath)) catch ()
	local p = substituteString launcherPath "\\" "\\\\"
	local src = "macroScript CreativeLaunch category:\"CreativeLaunch\" buttonText:\"CreativeLaunch\" tooltip:\"CreativeLaunch - скрипты\" icon:#(\"CreativeLaunch\", 1)\n" + \
		"(\n" + \
		"\ton execute do (\n" + \
		"\t\tglobal CL_dlg\n" + \
		"\t\tif CL_dlg != undefined and CL_dlg.open then (\n" + \
		"\t\t\ttry (cui.UnRegisterDialogBar CL_dlg) catch ()\n" + \
		"\t\t\ttry (destroyDialog CL_dlg) catch ()\n" + \
		"\t\t)\n" + \
		"\t\telse (\n" + \
		"\t\t\tlocal p = getINISetting ((getDir #plugcfg) + \"\\\\CreativeLaunch.ini\") \"Install\" \"path\"\n" + \
		"\t\t\tif p == \"\" or not (doesFileExist p) do p = \"" + p + "\"\n" + \
		"\t\t\tif not (doesFileExist p) do p = getOpenFileName caption:\"Где лежит CreativeLaunch.ms?\" types:\"CreativeLaunch|CreativeLaunch.ms|\"\n" + \
		"\t\t\tif p != undefined do fileIn p\n" + \
		"\t\t)\n" + \
		"\t)\n" + \
		"\ton isChecked do (CL_dlg != undefined and CL_dlg.open)\n" + \
		")\n"
	local ok = true
	try (execute src) catch (ok = false; format "CreativeLaunch: команда не создана: %\n" (getCurrentException()))
	if ok do (
		setINISetting iniPath "Install" "path" launcherPath
		setINISetting iniPath "Install" "macro" "3"
	)
	ok
)

/* ---------- запуск ---------- */

(
	local me = getThisScriptFilename()
	CL = CLCore()
	CL.root = getFilenamePath me
	CL.scriptsDir = (pathConfig.removePathLeaf (trimRight CL.root "\\")) + "\\scripts\\"
	CL.iniPath = (getDir #plugcfg) + "\\CreativeLaunch.ini"
	CL.theme = CL.warmTheme()
	CL.loadSettings()
	try (CL_registerMacro me CL.iniPath) catch ()
)

rollout CL_dlg "CreativeLaunch" width:300 height:720
(
	dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:300 height:720
	timer tmUpd "" interval:350 active:false

	on CL_dlg open do (
		try (CL.buildUI rootCtl)
		catch (messageBox ("CreativeLaunch не смог построить панель:\n" + (getCurrentException())) title:"CreativeLaunch")
		try (CL.placeBottom()) catch ()
		CL.updStarted = false
		tmUpd.active = true
	)
	on tmUpd tick do (
		try (CL.pollUpdateCheck()) catch (tmUpd.active = false)
	)
	on CL_dlg resized s do (
		rootCtl.width = s.x
		rootCtl.height = s.y
		try (CL.relayout(); CL.placeBottom()) catch ()
	)
	on CL_dlg close do (
		tmUpd.active = false
		try (CL.stopUpdateCheck()) catch ()
		CL.ui = undefined
	)
)

createDialog CL_dlg style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox, #style_resizing)
try (
	cui.RegisterDialogBar CL_dlg minSize:[240, 320] maxSize:[-1, -1] style:#(#cui_dock_left, #cui_dock_right, #cui_floatable, #cui_handles)
	cui.DockDialogBar CL_dlg #cui_dock_right
)
catch (format "CreativeLaunch: пристыковка не удалась, панель открыта окном: %\n" (getCurrentException()))
