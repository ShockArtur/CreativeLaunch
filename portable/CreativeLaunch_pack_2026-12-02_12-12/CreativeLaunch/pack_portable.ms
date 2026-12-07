/*
CreativeLaunch - сборка portable-папки                        v1.0
3ds Max 2022-2027

Scripting -> Run Script -> CreativeLaunch\pack_portable.ms
Рядом появляется папка portable\CreativeLaunch_pack_ГГГГ-ММ-ДД_ЧЧ-ММ:

  - CreativeLaunch и scripts целиком, с иконками, логотипом и пресетами;
  - из пары «ИМЯ.ms» / «ИМЯ (2).ms» берётся файл с большей версией в шапке
    и попадает в сборку под обычным именем ИМЯ.ms - дублей «(2)» внутри нет;
  - CHANGELOG берётся от той же, старшей версии;
  - versions, dist, portable, node_modules, .git, *.bak и ~* не копируются.

Пути нигде не прописаны: папку можно переносить куда угодно и запускать
«Запустить CreativeLaunch.ms» на любом компьютере.
Итог сборки - СБОРКА.txt в корне папки: список скриптов и их версии.
*/

global CLP_version = "1.0"

fn CLP_isDigit c = ((findString "0123456789" c) != undefined)

-- символ по номеру; за пределами строки - пустая строка (без падения)
fn CLP_charAt s i = (
	if i < 1 or i > s.count then "" else s[i]
)

-- максимальная версия вида vX.Y в первых maxLines строках (для .md - во всём файле)
fn CLP_verOf f maxLines = (
	local v = undefined
	if not (doesFileExist f) do return v
	local txt = ""
	try (txt = (dotNetClass "System.IO.File").ReadAllText f) catch (return v)
	local a = filterString txt "\n"
	local n = amin a.count maxLines
	for i = 1 to n do (
		local s = a[i]
		local sp = 1
		while sp <= s.count do (
			local k = findString (substring s sp -1) "v"
			if k == undefined do exit
			local vAt = sp + k
			local d1 = vAt
			while d1 <= s.count and (CLP_isDigit (CLP_charAt s d1)) do d1 += 1
			if d1 > vAt and d1 < s.count and (CLP_charAt s d1) == "." do (
				local d2 = d1 + 1
				while d2 <= s.count and (CLP_isDigit (CLP_charAt s d2)) do d2 += 1
				if d2 > d1 + 1 do (
					local maj = (substring s vAt (d1 - vAt)) as integer
					local mi = (substring s (d1 + 1) (d2 - d1 - 1)) as integer
					if maj != undefined and mi != undefined do (
						local cur = maj * 1000 + mi
						if v == undefined then (v = cur)
						else if cur > v then (v = cur)
					)
				)
			)
			sp = vAt + 1
		)
	)
	v
)

-- «CAMERA_BATCH (2).ms» -> «CAMERA_BATCH.ms»
fn CLP_canon nm = (
	local i = findString nm " (2)"
	if i == undefined then nm else ((substring nm 1 (i - 1)) + (substring nm (i + 4) -1))
)

-- копирует папку: на каждое каноническое имя остаётся один файл, самый новый
fn CLP_copyDir src dst = (
	local D = dotNetClass "System.IO.Directory"
	local F = dotNetClass "System.IO.File"
	local P = dotNetClass "System.IO.Path"
	D.CreateDirectory dst
	local groups = Dictionary #string
	local order = #()
	for f in (D.GetFiles src) do (
		local nm = P.GetFileName f
		if not (matchPattern nm pattern:"*.bak") and not (matchPattern nm pattern:"~*") do (
			local cn = CLP_canon nm
			if not (HasDictValue groups cn) do append order cn
			local a = #()
			if (HasDictValue groups cn) do a = GetDictValue groups cn
			local ml = 8
			if (matchPattern nm pattern:"*.md") do ml = 1000000
			append a #(f, (CLP_verOf f ml))
			PutDictValue groups cn a
		)
	)
	for cn in order do (
		local arr = GetDictValue groups cn
		local best = arr[1]
		for it in arr do (
			local bv = best[2]
			local iv = it[2]
			if iv != undefined do (
				if bv == undefined then (best = it)
				else if iv > bv then (best = it)
			)
		)
		F.Copy best[1] (P.Combine dst cn) true
	)
	for d in (D.GetDirectories src) do (
		local nm = P.GetFileName d
		local lo = toLower nm
		if lo != "versions" and lo != "dist" and lo != "portable" and lo != "node_modules" \
			and lo != ".git" and nm[1] != "." do (
			format "  %\\\n" nm
			CLP_copyDir d (P.Combine dst nm)
		)
	)
	undefined
)

fn CLP_line2 f = (
	local t = ""
	try (t = (dotNetClass "System.IO.File").ReadAllText f) catch (return "")
	local a = filterString t "\n"
	if a.count > 1 then (substituteString (trimLeft a[2]) "\r" "") else ""
)

(
	local D = dotNetClass "System.IO.Directory"
	local F = dotNetClass "System.IO.File"
	local P = dotNetClass "System.IO.Path"

	local here = getFilenamePath (getThisScriptFilename())
	local root = pathConfig.removePathLeaf (trimRight here "\\")
	if not (D.Exists (P.Combine root "scripts")) do (
		messageBox ("Не нашёл папку scripts рядом с CreativeLaunch:\n" + root) title:"CreativeLaunch"
		return false
	)

	local stamp = ((dotNetClass "System.DateTime").Now).ToString "yyyy-MM-dd_HH-mm"
	local top = P.Combine (P.Combine root "portable") ("CreativeLaunch_pack_" + stamp)

	try (
		D.CreateDirectory (P.Combine root "portable")
		if D.Exists top do D.Delete top true
		D.CreateDirectory top

		format "Сборка: %\n" top
		CLP_copyDir (P.Combine root "CreativeLaunch") (P.Combine top "CreativeLaunch")
		CLP_copyDir (P.Combine root "scripts") (P.Combine top "scripts")

		for nm in #("Запустить CreativeLaunch.ms", "ПРОЧТИ.txt") do (
			local f = P.Combine root nm
			if F.Exists f do F.Copy f (P.Combine top nm) true
		)

		-- список скриптов и версий
		local list = #()
		local cMain = P.Combine (P.Combine top "CreativeLaunch") "CreativeLaunch.ms"
		if F.Exists cMain do append list #("CreativeLaunch", (CLP_line2 cMain))
		for d in (D.GetDirectories (P.Combine top "scripts")) do (
			local nm = P.GetFileName d
			local isCommon = false
			if nm.count > 0 do isCommon = (nm[1] == "_")
			if isCommon then (
				for f in (D.GetFiles d) where (matchPattern (P.GetFileName f) pattern:"*.ms") do
					append list #(nm + "\\" + (P.GetFileName f), (CLP_line2 f))
			) else (
				local mm = P.Combine d (nm + ".ms")
				if F.Exists mm do append list #(nm, (CLP_line2 mm))
			)
		)
		local man = "CreativeLaunch portable, сборка " + stamp + "\r\n\r\n"
		for it in list do man += it[1] + "\r\n    " + it[2] + "\r\n"
		F.WriteAllText (P.Combine top "СБОРКА.txt") man (dotNetObject "System.Text.UTF8Encoding" false)

		format "Готово. Скриптов в сборке: %\n" list.count
		for it in list do format "  % | %\n" it[1] it[2]

		messageBox ("Portable-папка собрана:\n" + top + "\n\nЗапускать: «Запустить CreativeLaunch.ms» внутри неё.") title:"CreativeLaunch"
		shellLaunch "explorer.exe" ("\"" + top + "\"")
	)
	catch (
		local e = getCurrentException()
		format "Сборка не удалась: %\n" e
		messageBox ("Сборка не удалась:\n" + e) title:"CreativeLaunch"
	)
)
