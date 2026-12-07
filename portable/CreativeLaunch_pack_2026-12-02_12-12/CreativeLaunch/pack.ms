/*
CreativeLaunch - собрать архив для другого компьютера          v1.0

Scripting -> Run Script -> CreativeLaunch\pack.ms
В папке dist (рядом с CreativeLaunch и scripts) появится CreativeLaunch_ГГГГ-ММ-ДД_ЧЧ-ММ.zip.
В архив идут CreativeLaunch и scripts без папок versions (старые версии остаются только здесь),
плюс «Запустить CreativeLaunch.ms» и «ПРОЧТИ.txt» из корня.
На другом компьютере: распаковать куда угодно и запустить «Запустить CreativeLaunch.ms».
*/

global CL_packCopy

-- копирует папку без versions, dist и служебных файлов
fn CL_packCopy src dst = (
	local D = dotNetClass "System.IO.Directory"
	local F = dotNetClass "System.IO.File"
	local P = dotNetClass "System.IO.Path"
	D.CreateDirectory dst
	for f in (D.GetFiles src) do (
		local nm = P.GetFileName f
		if not (matchPattern nm pattern:"*.bak") and not (matchPattern nm pattern:"~*") do F.Copy f (P.Combine dst nm) true
	)
	for d in (D.GetDirectories src) do (
		local nm = P.GetFileName d
		if (toLower nm) != "versions" and (toLower nm) != "dist" and nm[1] != "." do CL_packCopy d (P.Combine dst nm)
	)
)

(
	local D = dotNetClass "System.IO.Directory"
	local F = dotNetClass "System.IO.File"
	local P = dotNetClass "System.IO.Path"
	local here = getFilenamePath (getThisScriptFilename())
	local root = pathConfig.removePathLeaf (trimRight here "\\")
	local stamp = ((dotNetClass "System.DateTime").Now).ToString "yyyy-MM-dd_HH-mm"
	local tmp = P.Combine (getDir #temp) ("CreativeLaunch_pack_" + stamp)
	local top = P.Combine tmp "CreativeLaunch_pack"
	local ok = true
	try (
		if D.Exists tmp do D.Delete tmp true
		CL_packCopy (P.Combine root "CreativeLaunch") (P.Combine top "CreativeLaunch")
		CL_packCopy (P.Combine root "scripts") (P.Combine top "scripts")
		for nm in #("Запустить CreativeLaunch.ms", "ПРОЧТИ.txt") do (
			local f = P.Combine root nm
			if F.Exists f do F.Copy f (P.Combine top nm) true
		)
		local dist = P.Combine root "dist"
		D.CreateDirectory dist
		local zip = P.Combine dist ("CreativeLaunch_" + stamp + ".zip")
		if F.Exists zip do F.Delete zip
		try (dotNet.loadAssembly "System.IO.Compression.ZipFile") catch ()
		(dotNetClass "System.IO.Compression.ZipFile").CreateFromDirectory top zip
		D.Delete tmp true
		messageBox ("Архив собран:\n" + zip + "\n\nНа другом компьютере: распаковать и запустить «Запустить CreativeLaunch.ms».") title:"CreativeLaunch"
		shellLaunch "explorer.exe" ("/select,\"" + zip + "\"")
	)
	catch (
		ok = false
		messageBox ("Архив не собрался:\n" + (getCurrentException())) title:"CreativeLaunch"
	)
)
