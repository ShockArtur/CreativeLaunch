/*
PANORAMA LINK - панорамы 360° с Яндекс.Карт для Environment  v1.0
3ds Max 2022-2027 (CreativeLaunch)

1. Запускает портативное приложение PanoramaLink.exe (открывается в браузере).
2. Позволяет в один клик назначить скачанную панораму (Сфера 2:1) в Environment 3ds Max
   (CoronaBitmap при наличии Corona или стандартный Bitmap сферического окружения).
3. Позволяет вращать панораму по азимуту (0..360°) прямо из окна.
*/

global PL_dlg, PL_UI, g_PL_Regions = #()
global PLH_onCmd, PLH_onInpLost, PLH_onInpKey, PLH_onFocusIn, PLH_onFocusOut

try(destroyDialog PL_dlg)catch()

struct PanoramaLinkUI
(
	dir = "",
	exePath = "",
	imgPath = "",
	rotDeg = 0.0,
	expVal = 1.0,
	root = undefined,
	uiImgPath = undefined,
	uiRot = undefined,
	uiExp = undefined,
	uiDot = undefined,
	uiStatus = undefined,

	cBg = color 36 31 27, cPanel = color 44 38 33, cCard = color 54 46 40,
	cInput = color 28 24 21, cText = color 238 228 214, cSub = color 168 152 136,
	cAccent = color 224 138 74, cAccentText = color 30 22 16, cLine = color 74 63 54,
	cOk = color 130 196 112, cErr = color 226 92 80,

	fn dc c = ((dotNetClass "System.Drawing.Color").FromArgb 255 (c.r as integer) (c.g as integer) (c.b as integer)),
	fn pt x y = (dotNetObject "System.Drawing.Point" (x as integer) (y as integer)),
	fn sz w h = (dotNetObject "System.Drawing.Size" (w as integer) (h as integer)),
	fn place ctl x y w h = (ctl.Location = pt x y; ctl.Size = sz (amax 1 w) (amax 1 h)),
	fn hand = ((dotNetClass "System.Windows.Forms.Cursors").Hand),
	fn fnt s bold:false = (
		local fs = dotNetClass "System.Drawing.FontStyle"
		local f = if bold then (dotNetObject "System.Drawing.Font" "Segoe UI" (s as float) fs.Bold) else (dotNetObject "System.Drawing.Font" "Segoe UI" (s as float))
		try(dotNet.setLifetimeControl f #dotnet)catch()
		f
	),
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
		local rgn = dotNetObject "System.Drawing.Region" gp
		if g_PL_Regions == undefined do g_PL_Regions = #()
		append g_PL_Regions rgn
		try(ctl.Region = rgn)catch()
		gp.Dispose()
	),
	fn mkPanel parent bc = (
		local p = dotNetObject "System.Windows.Forms.Panel"
		p.BackColor = dc bc
		if parent != undefined do parent.Controls.Add p
		p
	),
	fn mkLbl parent txt fsz fore bold:false align:#left = (
		local l = dotNetObject "System.Windows.Forms.Label"
		l.UseCompatibleTextRendering = false; l.AutoSize = false; l.AutoEllipsis = false
		l.Text = txt; l.Font = fnt fsz bold:bold; l.ForeColor = dc fore
		l.BackColor = (dotNetClass "System.Drawing.Color").Transparent
		local CA = dotNetClass "System.Drawing.ContentAlignment"
		l.TextAlign = if align == #center then CA.MiddleCenter else if align == #right then CA.MiddleRight else CA.MiddleLeft
		if parent != undefined do parent.Controls.Add l
		l
	),
	fn mkBtn parent txt bc fore tagStr bold:false fsz:9.0 = (
		local b = mkLbl parent txt fsz fore bold:bold align:#center
		b.BackColor = dc bc; b.Cursor = hand(); b.Tag = tagStr
		dotNet.addEventHandler b "Click" PLH_onCmd
		dotNet.setLifetimeControl b #dotnet
		b
	),
	fn mkInp parent txt tagStr x y w h align:#left = (
		local wrap = mkPanel parent cInput; place wrap x y w h; roundIt wrap 6
		local tb = dotNetObject "System.Windows.Forms.TextBox"
		tb.BorderStyle = (dotNetClass "System.Windows.Forms.BorderStyle").None
		tb.BackColor = dc cInput; tb.ForeColor = dc cText; tb.Font = fnt 8.5
		tb.Text = txt; tb.Tag = tagStr
		if align == #right do tb.TextAlign = (dotNetClass "System.Windows.Forms.HorizontalAlignment").Right
		place tb 5 4 (w - 10) (h - 6)
		wrap.Controls.Add tb
		dotNet.addEventHandler tb "Enter" PLH_onFocusIn
		dotNet.addEventHandler tb "GotFocus" PLH_onFocusIn
		dotNet.addEventHandler tb "MouseDown" PLH_onFocusIn
		dotNet.addEventHandler tb "Leave" PLH_onFocusOut
		dotNet.addEventHandler tb "LostFocus" PLH_onInpLost
		dotNet.addEventHandler tb "KeyDown" PLH_onInpKey
		dotNet.setLifetimeControl tb #dotnet
		tb
	),
	fn setStatus txt kind:#idle = (
		if uiStatus == undefined do return undefined
		uiStatus.Text = txt
		local c = case kind of (#ok: cOk; #err: cErr; default: cSub)
		uiStatus.ForeColor = dc c
		if uiDot != undefined do uiDot.BackColor = dc c
	),

	fn findExe = (
		local p1 = dir + "..\\..\\PanoramaLink\\PanoramaLink.exe"
		if doesFileExist p1 do return p1
		local p2 = dir + "..\\PanoramaLink\\PanoramaLink.exe"
		if doesFileExist p2 do return p2
		return ""
	),

	fn launchExe = (
		exePath = findExe()
		if exePath == "" or not (doesFileExist exePath) then (
			setStatus "Не найден PanoramaLink.exe рядом с CreativeLaunch!" kind:#err
			messageBox "Не найден файл PanoramaLink.exe в папке PanoramaLink." title:"PANORAMA LINK"
		) else (
			ShellLaunch exePath ""
			setStatus "PanoramaLink запущен (интерфейс откроется в браузере)" kind:#ok
		)
	),

	fn applyEnvFromFile fPath = (
		if fPath == "" or not (doesFileExist fPath) do (
			setStatus "Укажите существующий файл панорамы (.jpg / .png)" kind:#err
			return false
		)
		imgPath = fPath
		if uiImgPath != undefined do uiImgPath.Text = fPath

		local tex = undefined
		if (execute "CoronaBitmap") != undefined then (
			tex = CoronaBitmap filename:fPath name:"PanoramaLink_Env"
			try(tex.enviroMapping = 0)catch() -- 0 = Spherical
			try(tex.uvwOffset = [rotDeg / 360.0, 0, 0])catch()
			try(tex.output.output_amount = expVal)catch()
		) else (
			tex = Bitmaptexture filename:fPath name:"PanoramaLink_Env"
			try(tex.coords.mappingType = 1)catch() -- Environment
			try(tex.coords.mapping = 0)catch()     -- Spherical
			try(tex.coords.U_Offset = rotDeg / 360.0)catch()
			try(tex.output.output_amount = expVal)catch()
		)

		environmentMap = tex
		useEnvironmentMap = true
		try(if renderSceneDialog.isOpen() do renderSceneDialog.update())catch()
		setStatus ("Панорама назначена в Environment: " + (filenameFromPath fPath)) kind:#ok
		true
	),

	fn updateEnvRotationAndExp = (
		if environmentMap == undefined do return false
		try(
			if classOf environmentMap == CoronaBitmap then (
				try(environmentMap.uvwOffset = [rotDeg / 360.0, 0, 0])catch()
				try(environmentMap.output.output_amount = expVal)catch()
			) else if classOf environmentMap == Bitmaptexture then (
				try(environmentMap.coords.U_Offset = rotDeg / 360.0)catch()
				try(environmentMap.output.output_amount = expVal)catch()
			)
		)catch()
		try(redrawViews())catch()
		setStatus ("Поворот: " + (rotDeg as string) + "° · Яркость: " + (expVal as string)) kind:#ok
		true
	),

	fn buildWin rootCtl = (
		root = mkPanel rootCtl cBg
		place root 0 0 460 360

		-- Шапка
		local ic = dotNetObject "System.Windows.Forms.PictureBox"
		place ic 12 10 34 34
		ic.SizeMode = (dotNetClass "System.Windows.Forms.PictureBoxSizeMode").Zoom
		local icFile = dir + "icon.png"
		if doesFileExist icFile do (
			try(
				local bytes = (dotNetClass "System.IO.File").ReadAllBytes icFile
				local ms = dotNetObject "System.IO.MemoryStream" bytes
				local img = (dotNetClass "System.Drawing.Image").FromStream ms
				local bmp = dotNetObject "System.Drawing.Bitmap" img
				try(dotNet.setLifetimeControl bmp #dotnet)catch()
				ic.Image = bmp; img.Dispose(); ms.Dispose()
			)catch()
		)
		root.Controls.Add ic; roundIt ic 8
		local ttl = mkLbl root "PANORAMA LINK" 12.0 cText bold:true; place ttl 54 8 280 22
		local sub = mkLbl root "Яндекс.Карты 360° → Environment 3ds Max · v1.1" 8.5 cSub; place sub 54 28 340 16
		local bHelp = mkBtn root "?" cCard cText "help" bold:true fsz:10.0
		place bHelp 420 12 28 28; roundIt bHelp 0

		-- Блок 1: Запуск приложения
		local cApp = mkPanel root cPanel
		place cApp 12 54 436 82; roundIt cApp 10
		local lApp = mkLbl cApp "1. Скачать панораму 360° (в браузере, формат Сфера 2:1)" 9.0 cSub
		place lApp 12 8 412 18
		local bLaunch = mkBtn cApp "ЗАПУСТИТЬ PANORAMALINK (БРАУЗЕР)" cAccent cAccentText "launch" bold:true fsz:9.5
		place bLaunch 12 32 412 38; roundIt bLaunch 19

		-- Блок 2: Подключение в 3ds Max Environment
		local cEnv = mkPanel root cPanel
		place cEnv 12 146 436 176; roundIt cEnv 10
		local lEnv = mkLbl cEnv "2. Подключить скачанный файл в Environment (Spherical)" 9.0 cSub
		place lEnv 12 8 412 18

		uiImgPath = mkInp cEnv imgPath "img_path" 12 32 326 24
		local bBr = mkBtn cEnv "Обзор..." cCard cText "browse" fsz:8.5
		place bBr 344 32 80 24; roundIt bBr 6

		local lRot = mkLbl cEnv "Поворот (°):" 8.5 cSub; place lRot 12 68 78 22
		uiRot = mkInp cEnv (rotDeg as string) "rot" 92 68 62 22 align:#right
		local bR90 = mkBtn cEnv "+90°" cCard cText "rot90" fsz:8.0
		place bR90 160 68 46 22; roundIt bR90 6

		local lExp = mkLbl cEnv "Яркость:" 8.5 cSub; place lExp 226 68 60 22
		uiExp = mkInp cEnv (expVal as string) "exp" 288 68 60 22 align:#right

		local bApply = mkBtn cEnv "НАЗНАЧИТЬ В ENVIRONMENT" cCard cText "apply_env" bold:true fsz:9.0
		place bApply 12 104 412 32; roundIt bApply 8

		local bMat = mkBtn cEnv "Открыть Environment (8)" cCard cText "open_env" fsz:8.5
		place bMat 12 142 202 24; roundIt bMat 6
		local bClr = mkBtn cEnv "Сбросить Environment" cCard cErr "clear_env" fsz:8.5
		place bClr 222 142 202 24; roundIt bClr 6

		-- Статус
		uiDot = mkPanel root cSub; place uiDot 14 336 8 8; roundIt uiDot 0
		uiStatus = mkLbl root "Готов к работе." 8.5 cSub; place uiStatus 28 330 420 20
	)
)

PL_UI = PanoramaLinkUI()
PL_UI.dir = getFilenamePath (getThisScriptFilename())

fn PLH_onFocusIn s e = (enableAccelerators = false)
fn PLH_onFocusOut s e = (enableAccelerators = true)
fn PLH_onInpKey s e = (if e.KeyValue == 13 do (e.SuppressKeyPress = true; PLH_onInpLost s e))
fn PLH_onInpLost s e = (
	local tag = s.Tag as string
	case tag of (
		"img_path": PL_UI.imgPath = s.Text
		"rot": (local v = (substituteString s.Text "," ".") as float; if v != undefined do (PL_UI.rotDeg = v; PL_UI.updateEnvRotationAndExp()))
		"exp": (local v = (substituteString s.Text "," ".") as float; if v != undefined do (PL_UI.expVal = v; PL_UI.updateEnvRotationAndExp()))
	)
)
fn PLH_onCmd s e = (
	if PL_UI.uiImgPath != undefined do PL_UI.imgPath = PL_UI.uiImgPath.Text
	if PL_UI.uiRot != undefined do (local v = (substituteString PL_UI.uiRot.Text "," ".") as float; if v != undefined do PL_UI.rotDeg = v)
	if PL_UI.uiExp != undefined do (local v = (substituteString PL_UI.uiExp.Text "," ".") as float; if v != undefined do PL_UI.expVal = v)

	case (s.Tag as string) of (
		"help": (
			messageBox (
				"PANORAMA LINK v1.1\n\n" +
				"1. Нажмите «ЗАПУСТИТЬ PANORAMALINK» — откроется веб-приложение в браузере.\n" +
				"2. Вставьте ссылку на панораму Яндекс.Карт (оставьте режим «Сфера 2:1») и сохраните JPG/PNG.\n" +
				"3. Нажмите «Обзор...», выберите скачанный файл и нажмите «НАЗНАЧИТЬ В ENVIRONMENT».\n" +
				"4. Регулируйте «Поворот (°)» (+90°) и «Яркость» прямо из окна без захода в Material Editor."
			) title:"Справка — PANORAMA LINK"
		)
		"launch": PL_UI.launchExe()
		"browse": (
			local dlDir = (systemTools.getEnvVariable "USERPROFILE") + "\\Downloads\\"
			local f = getOpenFileName caption:"Выберите файл панорамы (JPG / PNG)" filename:dlDir types:"Images (*.jpg;*.jpeg;*.png)|*.jpg;*.jpeg;*.png|All (*.*)|*.*"
			if f != undefined do PL_UI.applyEnvFromFile f
		)
		"rot90": (
			PL_UI.rotDeg = mod (PL_UI.rotDeg + 90.0) 360.0
			if PL_UI.uiRot != undefined do PL_UI.uiRot.Text = (PL_UI.rotDeg as string)
			PL_UI.updateEnvRotationAndExp()
		)
		"apply_env": PL_UI.applyEnvFromFile PL_UI.imgPath
		"open_env": (actionMan.executeAction 0 "40029") -- Environment and Effects dialog
		"clear_env": (environmentMap = undefined; useEnvironmentMap = false; PL_UI.setStatus "Environment очищен" kind:#idle)
	)
)

rollout PL_dlg "PANORAMA LINK v1.1" width:460 height:360
(
	dotNetControl rootCtl "System.Windows.Forms.Panel" pos:[0, 0] width:460 height:360
	on PL_dlg open do (PL_UI.buildWin rootCtl)
	on PL_dlg close do (enableAccelerators = true)
)

createDialog PL_dlg style:#(#style_titlebar, #style_border, #style_sysmenu, #style_minimizebox)
