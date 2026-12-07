/*
CreativeLaunch - запуск из корня папки.
Перетащи этот файл во вьюпорт 3ds Max или открой через Scripting -> Run Script.
Лаунчер откроется справа и сам создаст команду «CreativeLaunch» для кнопки на панели.
*/
(
	local launcher = (getFilenamePath (getThisScriptFilename())) + "CreativeLaunch\\CreativeLaunch.ms"
	if doesFileExist launcher then fileIn launcher
	else messageBox ("Не найден лаунчер:\n" + launcher + "\n\nПапки CreativeLaunch и scripts должны лежать рядом с этим файлом.") title:"CreativeLaunch"
)
