@echo off
chcp 65001 >nul
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ver = (Get-Content 'version.ini' | Where-Object { $_ -match '^version=' }) -replace '^version=',''; " ^
  "Write-Host ('=== Сборка обновления v' + $ver + ' ===') -ForegroundColor Cyan; " ^
  "Compress-Archive -Path 'CreativeLaunch', 'scripts' -DestinationPath 'CreativeLaunch_update.zip' -Force; " ^
  "Write-Host 'Архив CreativeLaunch_update.zip создан.' -ForegroundColor Green; " ^
  "git push; " ^
  "Start-Process ('https://github.com/ShockArtur/CreativeLaunch/releases/new?tag=v' + $ver); " ^
  "Write-Host 'Перетащите CreativeLaunch_update.zip в окно браузера и нажмите Publish release!' -ForegroundColor Yellow"
pause
