/*
CreativeLaunch - установка                               v1.1

Достаточно просто запустить лаунчер: Scripting -> Run Script -> CreativeLaunch.ms
(или перетащить «Запустить CreativeLaunch.ms» из корня архива во вьюпорт).
Этот файл делает то же самое и подсказывает, где найти кнопку.

Лаунчер сам создаёт команду «CreativeLaunch» (категория CreativeLaunch). Её можно:
  - вынести кнопкой на панель: Customize -> Customize User Interface -> Toolbars,
    категория CreativeLaunch, перетащить «CreativeLaunch» на панель;
  - повесить на горячую клавишу: Customize -> Hotkey Editor, найти «CreativeLaunch».
Повторное нажатие закрывает панель. Перенесли папку - просто запусти лаунчер из нового места.
*/

(
	local launcher = (getFilenamePath (getThisScriptFilename())) + "CreativeLaunch.ms"
	if not (doesFileExist launcher) then
		messageBox ("Не найден CreativeLaunch.ms рядом с install.ms:\n" + launcher) title:"CreativeLaunch"
	else (
		fileIn launcher
		messageBox ("CreativeLaunch установлен.\n\n" + \
			"Кнопка на панели: Customize -> Customize User Interface -> Toolbars,\n" + \
			"категория CreativeLaunch, перетащи «CreativeLaunch» на панель.\n\n" + \
			"Горячая клавиша: Customize -> Hotkey Editor, найди «CreativeLaunch».") title:"CreativeLaunch"
	)
)
