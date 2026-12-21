[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('OpenChat', 'Test', 'Send')]
    [string]$Mode,
    [Parameter(Mandatory = $true)]
    [string]$TargetChatName,
    [Parameter(Mandatory = $true)]
    [string]$StatusPath,
    [string]$ManifestPath,
    [string]$SceneName = '3ds Max scene',
    [int]$DurationSeconds = 0,
    [int]$SearchX = 180,
    [int]$SearchY = 52,
    [int]$AllChatsX = 35,
    [int]$AllChatsY = 100,
    [int]$UploadBaseDelaySeconds = 5
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$LogPath = Join-Path (Split-Path -Parent $StatusPath) 'PostRenderManager.log'

function Write-Log([string]$Text) {
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $line = '[{0}] {1}{2}' -f [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'), $Text, [Environment]::NewLine
        [System.IO.File]::AppendAllText($LogPath, $line, [System.Text.UTF8Encoding]::new($false))
    } catch { }
}
function Set-Status([string]$Text) {
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $parent = Split-Path -Parent $StatusPath
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        [System.IO.File]::WriteAllText($StatusPath, $Text, [System.Text.UTF8Encoding]::new($false))
        Write-Log $Text
    } catch { }
}

$nativeSource = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class PRMNative {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
    [DllImport("user32.dll", SetLastError=true)] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll", SetLastError=true)] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);
    [DllImport("user32.dll", SetLastError=true)] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    public delegate bool EnumChildProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr hWndParent, EnumChildProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr hDlg, int nIDDlgItem);
    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern bool SetWindowText(IntPtr hWnd, string lpString);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    public static IntPtr FindDialogForProcess(uint processId) {
        IntPtr found = IntPtr.Zero;
        EnumWindowsProc callback = delegate(IntPtr hWnd, IntPtr lParam) {
            if (!IsWindowVisible(hWnd)) return true;
            uint ownerPid = 0; GetWindowThreadProcessId(hWnd, out ownerPid);
            if (ownerPid != processId) return true;
            StringBuilder cls = new StringBuilder(128); GetClassName(hWnd, cls, cls.Capacity);
            if (cls.ToString() == "#32770") { found = hWnd; return false; }
            return true;
        };
        EnumWindows(callback, IntPtr.Zero);
        return found;
    }
    public static void KeyTap(byte vk) {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(45);
        keybd_event(vk, 0, 0x0002, UIntPtr.Zero);
    }
    public static void KeyChord(byte modifier, byte vk) {
        keybd_event(modifier, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(35);
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(45);
        keybd_event(vk, 0, 0x0002, UIntPtr.Zero);
        keybd_event(modifier, 0, 0x0002, UIntPtr.Zero);
    }
    [DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool SetFocus(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(uint dwProcessId);
    public const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
    public const uint MOUSEEVENTF_LEFTUP = 0x0004;
    public const uint WM_COMMAND = 0x0111;
    public static IntPtr FindTopWindowForProcess(uint processId) {
        IntPtr best = IntPtr.Zero;
        int bestScore = Int32.MinValue;
        EnumWindowsProc callback = delegate(IntPtr hWnd, IntPtr lParam) {
            uint ownerPid = 0;
            GetWindowThreadProcessId(hWnd, out ownerPid);
            if (ownerPid != processId) return true;
            StringBuilder cls = new StringBuilder(128);
            GetClassName(hWnd, cls, cls.Capacity);
            string className = cls.ToString();
            if (className == "#32770") return true;
            StringBuilder titleBuffer = new StringBuilder(512);
            GetWindowText(hWnd, titleBuffer, titleBuffer.Capacity);
            string title = titleBuffer.ToString();
            int score = 0;
            if (GetWindow(hWnd, 4) == IntPtr.Zero) score += 100;
            if (IsWindowVisible(hWnd)) score += 20;
            if (title.IndexOf("Telegram", StringComparison.OrdinalIgnoreCase) >= 0) score += 1000;
            if (className.IndexOf("Qt", StringComparison.OrdinalIgnoreCase) >= 0) score += 100;
            if (String.IsNullOrEmpty(className)) score -= 100;
            if (score > bestScore) { bestScore = score; best = hWnd; }
            return true;
        };
        EnumWindows(callback, IntPtr.Zero);
        return best;
    }
    public static bool Activate(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return false;
        // SW_RESTORE (9) restores a minimized/hidden top-level window without
        // forcing it to maximized state as SW_SHOWMAXIMIZED (3) did before.
        ShowWindowAsync(hWnd, 9);
        IntPtr fg = GetForegroundWindow();
        uint targetPid, fgPid;
        uint targetThread = GetWindowThreadProcessId(hWnd, out targetPid);
        uint fgThread = fg == IntPtr.Zero ? 0 : GetWindowThreadProcessId(fg, out fgPid);
        uint currentThread = GetCurrentThreadId();
        if (fgThread != 0) AttachThreadInput(currentThread, fgThread, true);
        if (targetThread != 0) AttachThreadInput(currentThread, targetThread, true);
        BringWindowToTop(hWnd);
        bool ok = SetForegroundWindow(hWnd);
        SetFocus(hWnd);
        if (targetThread != 0) AttachThreadInput(currentThread, targetThread, false);
        if (fgThread != 0) AttachThreadInput(currentThread, fgThread, false);
        return ok || GetForegroundWindow() == hWnd;
    }
    public static void Click(int x, int y) {
        SetCursorPos(x,y);
        System.Threading.Thread.Sleep(80);
        mouse_event(MOUSEEVENTF_LEFTDOWN,0,0,0,UIntPtr.Zero);
        mouse_event(MOUSEEVENTF_LEFTUP,0,0,0,UIntPtr.Zero);
    }
}
'@
if (-not ('PRMNative' -as [type])) { Add-Type -TypeDefinition $nativeSource -Language CSharp }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Security
function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
    Add-Type -AssemblyName UIAutomationClient -ErrorAction Stop
    Add-Type -AssemblyName UIAutomationTypes -ErrorAction Stop
} catch {
    throw ('Не удалось загрузить Windows UI Automation: ' + $_.Exception.Message)
}

function Get-TelegramExecutablePath($Process) {
    $exe = ''
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $exe = [string]$Process.Path } catch { }
    if ([string]::IsNullOrWhiteSpace($exe)) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $exe = [string]$Process.MainModule.FileName } catch { }
    }
    if ([string]::IsNullOrWhiteSpace($exe)) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
            $wmiProcess = Get-CimInstance -ClassName Win32_Process -Filter ("ProcessId = {0}" -f $Process.Id) -ErrorAction Stop
            if ($null -ne $wmiProcess) { $exe = [string]$wmiProcess.ExecutablePath }
        } catch { Write-Log ('Could not resolve Telegram executable path through CIM: ' + $_.Exception.Message) }
    }
    if ($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)) { return $exe }
    return ''
}

function Get-TelegramHandle($Process) {
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $Process.Refresh() } catch { }
    $h = [IntPtr]::Zero
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $h = [IntPtr]$Process.MainWindowHandle } catch { }
    if ($h -eq [IntPtr]::Zero -or -not [PRMNative]::IsWindow($h)) {
        $h = [PRMNative]::FindTopWindowForProcess([uint32]$Process.Id)
    }
    if ($h -ne [IntPtr]::Zero -and [PRMNative]::IsWindow($h)) {
        $Process | Add-Member -MemberType NoteProperty -Name PRMWindowHandle -Value $h -Force
        return $h
    }
    return [IntPtr]::Zero
}

function Restore-TelegramWindow($Process) {
    $h = Get-TelegramHandle $Process
    $isVisible = ($h -ne [IntPtr]::Zero -and [PRMNative]::IsWindowVisible($h))

    if (-not $isVisible) {
        $exe = Get-TelegramExecutablePath $Process
        if ($exe) {
            Set-Status 'PROGRESS|Telegram свёрнут в трей. Восстанавливаю главное окно...'
            Write-Log ("Telegram main window is hidden. Relaunching existing executable to request single-instance activation: {0}" -f $exe)
            function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                # Telegram Desktop is a single-instance application. Starting its
                # executable again forwards an activation request to the running
                # instance; Telegram then runs its own showFromTray/activate path.
                Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) -WindowStyle Normal -ErrorAction Stop | Out-Null
            } catch {
                Write-Log ('Relaunch activation request failed: ' + $_.Exception.Message)
            }

            for ($attempt = 0; $attempt -lt 16; $attempt++) {
                Start-Sleep -Milliseconds 500
                function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $Process.Refresh() } catch { }
                $h = Get-TelegramHandle $Process
                if ($h -ne [IntPtr]::Zero -and [PRMNative]::IsWindowVisible($h)) {
                    $isVisible = $true
                    break
                }
            }
        } else {
            Write-Log 'Telegram executable path is unavailable; trying direct Win32 restore of the hidden top-level window.'
        }
    }

    if ($h -eq [IntPtr]::Zero -or -not [PRMNative]::IsWindow($h)) {
        throw 'Процесс Telegram найден, но главное окно не обнаружено. Проверьте, что Telegram Desktop запущен под той же учётной записью Windows.'
    }

    if (-not [PRMNative]::IsWindowVisible($h)) {
        Write-Log ("Telegram HWND {0} remains hidden after activation request; forcing Win32 show/restore." -f $h)
        [void][PRMNative]::ShowWindowAsync($h, 5) # SW_SHOW
        [void][PRMNative]::PostMessage($h, 0x0112, [IntPtr]0xF120, [IntPtr]::Zero) # WM_SYSCOMMAND / SC_RESTORE
        [void][PRMNative]::ShowWindowAsync($h, 9) # SW_RESTORE
        Start-Sleep -Milliseconds 700
    }

    if (-not [PRMNative]::Activate($h)) {
        Start-Sleep -Milliseconds 400
        [void][PRMNative]::ShowWindowAsync($h, 9)
        if (-not [PRMNative]::Activate($h)) {
            throw 'Не удалось восстановить Telegram из системного трея. Проверьте, что окно не заблокировано системным диалогом.'
        }
    }
    Start-Sleep -Milliseconds 700
    if (-not [PRMNative]::IsWindowVisible($h)) {
        throw 'Telegram получил команду восстановления, но главное окно осталось скрытым. Смотрите PostRenderManager.log.'
    }
    $Process | Add-Member -MemberType NoteProperty -Name PRMWindowHandle -Value $h -Force
    Write-Log ("Telegram window restored: pid={0}, hwnd={1}, visible={2}, title='{3}'" -f $Process.Id, $h, [PRMNative]::IsWindowVisible($h), $Process.MainWindowTitle)
    return $h
}

function Get-TelegramWindow {
    $all = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'Telegram' })
    if ($all.Count -eq 0) {
        throw 'Telegram Desktop не запущен. Запустите приложение и войдите в аккаунт.'
    }
    Write-Log ("Telegram-like processes: " + (($all | ForEach-Object { function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $_.Refresh() } catch { }; "{0}(pid={1}, hwnd={2}, title='{3}')" -f $_.ProcessName, $_.Id, $_.MainWindowHandle, $_.MainWindowTitle }) -join '; '))

    # Prefer the process with a visible main window; if it is in the tray,
    # Restore-TelegramWindow re-activates the existing instance automatically.
    $candidates = @($all | Sort-Object { function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $_.Refresh() } catch { }; if ($_.MainWindowHandle -ne 0 -and [PRMNative]::IsWindowVisible([IntPtr]$_.MainWindowHandle)) { 0 } else { 1 } })
    foreach ($p in $candidates) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
            [void](Restore-TelegramWindow $p)
            return $p
        } catch {
            Write-Log ("Telegram candidate PID {0} could not be restored: {1}" -f $p.Id, $_.Exception.Message)
        }
    }
    throw 'Telegram Desktop найден среди процессов, но ни одно его окно не удалось восстановить. Смотрите PostRenderManager.log.'
}

function Send-Key([string]$Keys) {
    switch ($Keys.ToLowerInvariant()) {
        '^a'      { [PRMNative]::KeyChord([byte]0x11, [byte]0x41) }
        '^v'      { [PRMNative]::KeyChord([byte]0x11, [byte]0x56) }
        '^o'      { [PRMNative]::KeyChord([byte]0x11, [byte]0x4F) }
        '^j'      { [PRMNative]::KeyChord([byte]0x11, [byte]0x4A) }
        '{enter}' { [PRMNative]::KeyTap([byte]0x0D) }
        '{down}'  { [PRMNative]::KeyTap([byte]0x28) }
        '{tab}'   { [PRMNative]::KeyTap([byte]0x09) }
        '{esc}'   { [PRMNative]::KeyTap([byte]0x1B) }
        default   { [System.Windows.Forms.SendKeys]::SendWait($Keys) }
    }
    Start-Sleep -Milliseconds 220
}

function Paste-Text([string]$Value) {
    [System.Windows.Forms.Clipboard]::SetText($Value, [System.Windows.Forms.TextDataFormat]::UnicodeText)
    Send-Key '^v'
}
function Get-WindowBounds([IntPtr]$Handle) {
    $rect = New-Object PRMNative+RECT
    if (-not [PRMNative]::GetWindowRect($Handle, [ref]$rect)) { throw 'Не удалось определить размеры окна Telegram Desktop.' }
    return $rect
}
function Click-At([IntPtr]$TelegramHandle, [int]$RelativeX, [int]$RelativeY) {
    $r = Get-WindowBounds $TelegramHandle
    [PRMNative]::Click(($r.Left + $RelativeX), ($r.Top + $RelativeY))
    Start-Sleep -Milliseconds 250
}
function Activate-Telegram($Process) {
    $h = Get-TelegramHandle $Process
    if ($h -eq [IntPtr]::Zero -or -not [PRMNative]::IsWindowVisible($h)) {
        $h = Restore-TelegramWindow $Process
    } elseif (-not [PRMNative]::Activate($h)) {
        Start-Sleep -Milliseconds 500
        $h = Restore-TelegramWindow $Process
    }
    Start-Sleep -Milliseconds 500
    return $h
}
function Click-AllChatsTab($Process, [IntPtr]$TelegramHandle) {
    # Telegram Desktop keeps the Archive as a separate navigation context.
    # Always return to "All chats" before searching, otherwise a name search
    # can resolve against the currently open Archive and select an unrelated chat.
    Set-Status 'PROGRESS|Переключаю Telegram на «Все чаты» перед поиском...'
    $clickedByUIA = $false
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($TelegramHandle)
        if ($null -ne $root) {
            $all = $root.FindAll(
                [System.Windows.Automation.TreeScope]::Descendants,
                [System.Windows.Automation.Condition]::TrueCondition
            )
            $matches = @()
            foreach ($element in $all) {
                function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                    $name = ([string]$element.Current.Name).Trim()
                    if ($name -match '^(?i:Все\s+чаты|All\s+chats)$' -and -not $element.Current.IsOffscreen) {
                        $matches += $element
                    }
                } catch { }
            }
            foreach ($element in $matches) {
                function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                    $invoke = $null
                    if ($element.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$invoke)) {
                        $invoke.Invoke()
                        $clickedByUIA = $true
                    } else {
                        $bounds = $element.Current.BoundingRectangle
                        if (-not $bounds.IsEmpty -and $bounds.Width -gt 0 -and $bounds.Height -gt 0) {
                            [PRMNative]::Click([int]($bounds.Left + ($bounds.Width / 2)), [int]($bounds.Top + ($bounds.Height / 2)))
                            $clickedByUIA = $true
                        }
                    }
                    if ($clickedByUIA) { break }
                } catch {
                    Write-Log ('Could not invoke All Chats UIA element: ' + $_.Exception.Message)
                }
            }
        }
    } catch {
        Write-Log ('All Chats UIA lookup failed; using known sidebar coordinates: ' + $_.Exception.Message)
    }

    if (-not $clickedByUIA) {
        # Fallback coordinates match the All chats icon in the narrow left rail.
        # They are relative to Telegram's window and can be overridden in this script.
        Write-Log ("Clicking All chats tab by fallback coordinates: x={0}, y={1}" -f $AllChatsX, $AllChatsY)
        Click-At $TelegramHandle $AllChatsX $AllChatsY
    } else {
        Write-Log 'Clicked Telegram All chats navigation item through UI Automation.'
        Start-Sleep -Milliseconds 350
    }
    Start-Sleep -Milliseconds 650
}

function Get-SavedTelegramPasscode {
    $passPath = Join-Path (Split-Path -Parent $StatusPath) 'tg_passcode.dat'
    if (-not (Test-Path -LiteralPath $passPath -PathType Leaf)) { return '' }
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $b64 = ([System.IO.File]::ReadAllText($passPath, [System.Text.UTF8Encoding]::new($false))).Trim()
        if ([string]::IsNullOrWhiteSpace($b64)) { return '' }
        $encBytes = [Convert]::FromBase64String($b64)
        $plainBytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $encBytes,
            $null,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        return [System.Text.Encoding]::UTF8.GetString($plainBytes)
    } catch {
        Write-Log ('Could not decrypt tg_passcode.dat: ' + $_.Exception.Message)
        return ''
    }
}

function Test-TelegramLockScreen([IntPtr]$TelegramHandle) {
    $info = [PSCustomObject]@{ IsLocked = $false; PassEdit = $null }
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($TelegramHandle)
        if ($null -eq $root) { return $info }
        $all = $root.FindAll(
            [System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.Condition]::TrueCondition
        )
        $hasUnlockedUI = $false
        $hasExactLockControl = $false
        $passwordEdits = @()
        $allEdits = @()
        foreach ($el in $all) {
            function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                if ($el.Current.IsOffscreen) { continue }
                $nm = ([string]$el.Current.Name).Trim()
                # Любой явный элемент основного интерфейса чатов означает, что Telegram разблокирован
                if ($nm -match '^(?i:Все\s+чаты|All\s+chats|Поиск|Search|Написать\s+сообщение.*|Write\s+a\s+message.*|Избранное|Saved\s+Messages|Архив|Archive)$') {
                    $hasUnlockedUI = $true
                    break
                }
                if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::Edit) {
                    $allEdits += $el
                    if ($el.Current.IsPassword) {
                        $passwordEdits += $el
                    }
                    if ($nm -match '(?i:поиск|search|написать\s+сообщение|write\s+a\s+message)') {
                        $hasUnlockedUI = $true
                        break
                    }
                } elseif ($nm -match '^(?i:Разблокировать|Unlock|Введите\s+код-пароль|Enter\s+your\s+local\s+passcode|Enter\s+your\s+passcode|Ваш\s+код-пароль|Your\s+passcode|Выйти|Log\s+out)$') {
                    $hasExactLockControl = $true
                }
            } catch { }
        }
        # Экран блокировки: НЕТ элементов чатов/поиска, и есть либо поле пароля (IsPassword=true), либо точная кнопка/надпись блокировки при <= 1 Edit
        if (-not $hasUnlockedUI) {
            if ($passwordEdits.Count -gt 0) {
                $info.IsLocked = $true
                $info.PassEdit = $passwordEdits[0]
            } elseif ($hasExactLockControl -and $allEdits.Count -le 1) {
                $info.IsLocked = $true
                if ($allEdits.Count -eq 1) { $info.PassEdit = $allEdits[0] }
            }
        }
    } catch {
        Write-Log ('Lock screen check failed: ' + $_.Exception.Message)
    }
    return $info
}

function Unlock-TelegramIfNeeded($Process, [IntPtr]$TelegramHandle) {
    $lock = Test-TelegramLockScreen $TelegramHandle
    if (-not $lock.IsLocked) { return }

    Write-Log 'Telegram Desktop lock screen detected.'
    $pass = Get-SavedTelegramPasscode
    if ([string]::IsNullOrEmpty($pass)) {
        throw 'Telegram Desktop заблокирован код-паролем. Укажите код-пароль во вкладке «4. Telegram» или разблокируйте Telegram вручную.'
    }

    Set-Status 'PROGRESS|Telegram заблокирован. Ввожу сохранённый код-пароль...'
    $h = Activate-Telegram $Process
    if ($null -ne $lock.PassEdit) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
            $b = $lock.PassEdit.Current.BoundingRectangle
            if (-not $b.IsEmpty -and $b.Width -gt 0 -and $b.Height -gt 0) {
                [PRMNative]::Click([int]($b.Left + ($b.Width / 2)), [int]($b.Top + ($b.Height / 2)))
                Start-Sleep -Milliseconds 150
            } else {
                $lock.PassEdit.SetFocus()
                Start-Sleep -Milliseconds 150
            }
        } catch { }
    }
    Send-Key '^a'
    Paste-Text $pass
    Start-Sleep -Milliseconds 120
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { [System.Windows.Forms.Clipboard]::Clear() } catch { }
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 1000

    $after = Test-TelegramLockScreen $h
    if ($after.IsLocked) {
        throw 'Не удалось разблокировать Telegram Desktop. Проверьте правильность код-пароля во вкладке «4. Telegram».'
    }
    Write-Log 'Telegram Desktop unlocked successfully.'
}

function Open-TargetChat($Process) {
    $h = Activate-Telegram $Process
    Unlock-TelegramIfNeeded $Process $h
    Click-AllChatsTab $Process $h
    Set-Status 'PROGRESS|Открываю поиск после переключения на «Все чаты»...'
    # Search only after explicitly leaving Archive and returning to All chats.
    Click-At $h $SearchX $SearchY
    Send-Key '^a'
    Paste-Text $TargetChatName
    Set-Status "PROGRESS|Ищу чат среди всех чатов: $TargetChatName"
    Start-Sleep -Milliseconds 1400
    Send-Key '{DOWN}'
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 900
    $fg = [PRMNative]::GetForegroundWindow()
    [uint32]$fgPid = 0
    if ($fg -ne [IntPtr]::Zero) { [void][PRMNative]::GetWindowThreadProcessId($fg, [ref]$fgPid) }
    if ($fgPid -ne [uint32]$Process.Id) { [void][PRMNative]::Activate($h); Start-Sleep -Milliseconds 250 }
    Set-Status "PROGRESS|Открыт выбранный чат. Подготавливаю вложения..."
    return $h
}

function Focus-MessageComposer($Process, [IntPtr]$TelegramHandle) {
    # After Open-TargetChat, explicitly move focus away from Telegram's search
    # box and into the message composer. Prefer UI Automation when Telegram
    # exposes the bottom-right edit control; use a geometry-based click as a
    # fallback for Qt builds with a sparse UIA tree.
    $r = Get-WindowBounds $TelegramHandle
    $width = $r.Right - $r.Left
    $height = $r.Bottom - $r.Top
    $focusedByUIA = $false

    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($TelegramHandle)
        if ($null -ne $root) {
            $all = $root.FindAll(
                [System.Windows.Automation.TreeScope]::Descendants,
                [System.Windows.Automation.Condition]::TrueCondition
            )
            $candidates = New-Object 'System.Collections.Generic.List[object]'
            foreach ($element in $all) {
                function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                    if ($element.Current.IsOffscreen) { continue }
                    $controlType = [string]$element.Current.ControlType.ProgrammaticName
                    if ($controlType -notin @('ControlType.Edit', 'ControlType.Document')) { continue }
                    $bounds = $element.Current.BoundingRectangle
                    if ($bounds.IsEmpty -or $bounds.Width -lt 120 -or $bounds.Height -lt 12) { continue }
                    $relativeBottom = $bounds.Bottom - $r.Top
                    $relativeLeft = $bounds.Left - $r.Left
                    # The composer is a wide input near the bottom of the chat
                    # pane; Telegram's global search field is near the top.
                    if ($relativeBottom -lt ($height * 0.70)) { continue }
                    if ($relativeLeft -lt ($width * 0.22)) { continue }
                    $score = ([double]$bounds.Width * 2.0) + ([double]$relativeBottom * 4.0)
                    $candidates.Add([pscustomobject]@{ Element = $element; Score = $score; Bounds = $bounds })
                } catch { }
            }
            foreach ($candidate in @($candidates | Sort-Object Score -Descending)) {
                function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                    $candidate.Element.SetFocus()
                    Start-Sleep -Milliseconds 200
                    if ($candidate.Element.Current.HasKeyboardFocus) {
                        $focusedByUIA = $true
                        Write-Log ("Focused Telegram message composer through UI Automation: bounds={0}" -f $candidate.Bounds)
                        break
                    }
                } catch {
                    Write-Log ('UIA focus on message composer failed: ' + $_.Exception.Message)
                }
            }
        }
    } catch {
        Write-Log ('Message composer UIA search failed; using coordinate fallback: ' + $_.Exception.Message)
    }

    if (-not $focusedByUIA) {
        # Coordinates are relative to the restored Telegram main window. Keep
        # the click inside the right-hand chat pane and near its bottom input.
        $composerX = [Math]::Min(($width - 100), [Math]::Max(520, [int]($width * 0.60)))
        $composerY = [Math]::Max(180, $height - 58)
        if ($composerX -le 0 -or $composerY -ge $height) {
            throw 'Не удалось определить область поля сообщения Telegram Desktop.'
        }
        Click-At $TelegramHandle $composerX $composerY
        Start-Sleep -Milliseconds 250
        Write-Log ("Focused Telegram message composer by coordinate fallback: x={0}, y={1}" -f $composerX, $composerY)
    }

    $fg = [PRMNative]::GetForegroundWindow()
    [uint32]$fgPid = 0
    if ($fg -ne [IntPtr]::Zero) { [void][PRMNative]::GetWindowThreadProcessId($fg, [ref]$fgPid) }
    if ($fgPid -ne [uint32]$Process.Id) {
        [void][PRMNative]::Activate($TelegramHandle)
        Start-Sleep -Milliseconds 250
        $fg = [PRMNative]::GetForegroundWindow()
        $fgPid = 0
        if ($fg -ne [IntPtr]::Zero) { [void][PRMNative]::GetWindowThreadProcessId($fg, [ref]$fgPid) }
    }
    if ($fgPid -ne [uint32]$Process.Id) {
        throw 'Фокус не перешёл в Telegram Desktop. Тестовое сообщение не отправлено.'
    }
    return $true
}

function Send-TestMessage($Process) {
    # Use exactly the same navigation path as render delivery: restore Telegram,
    # switch to All Chats, search the saved target name, and open the result.
    # The previous implementation skipped Open-TargetChat and could paste the
    # test text into the search field instead of the selected conversation.
    Set-Status "PROGRESS|Открываю сохранённый чат тем же способом, что и при отправке рендеров..."
    $h = Open-TargetChat $Process
    Start-Sleep -Milliseconds 350
    $h = Activate-Telegram $Process

    Set-Status "PROGRESS|Чат открыт. Перевожу фокус в поле сообщения..."
    [void](Focus-MessageComposer $Process $h)
    $test = 'Batch-Render Manager: тестовое сообщение. Проверка отправки от моего аккаунта Telegram.'
    Paste-Text $test
    Start-Sleep -Milliseconds 180
    Send-Key '{ENTER}'
    Start-Sleep -Seconds 2
    Write-Log ("Test message sent using the same All Chats/search/chat-selection flow as render delivery. TargetChat='{0}'" -f $TargetChatName)
}
function Get-WindowClassName([IntPtr]$Handle) {
    if ($Handle -eq [IntPtr]::Zero) { return '' }
    $sb = New-Object System.Text.StringBuilder 128
    [void][PRMNative]::GetClassName($Handle, $sb, $sb.Capacity)
    return $sb.ToString()
}
function Get-WindowCaption([IntPtr]$Handle) {
    if ($Handle -eq [IntPtr]::Zero) { return '' }
    $sb = New-Object System.Text.StringBuilder 256
    [void][PRMNative]::GetWindowText($Handle, $sb, $sb.Capacity)
    return $sb.ToString()
}
function Get-OpenFileDialog([int]$TimeoutSeconds = 15, [int]$TelegramProcessId = 0) {
    $until = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ([DateTime]::UtcNow -lt $until) {
        $fg = [PRMNative]::GetForegroundWindow()
        if ($fg -ne [IntPtr]::Zero -and (Get-WindowClassName $fg) -eq '#32770') {
            [uint32]$ownerPid = 0
            [void][PRMNative]::GetWindowThreadProcessId($fg, [ref]$ownerPid)
            if ($TelegramProcessId -eq 0 -or $ownerPid -eq [uint32]$TelegramProcessId) { return $fg }
        }
        if ($TelegramProcessId -ne 0) {
            $owned = [PRMNative]::FindDialogForProcess([uint32]$TelegramProcessId)
            if ($owned -ne [IntPtr]::Zero) { return $owned }
        }
        Start-Sleep -Milliseconds 200
    }
    return [IntPtr]::Zero
}

function Get-DialogEditControl([IntPtr]$Dialog) {
    # Prefer the documented common-dialog filename edit control ID (edt1).
    $candidate = [PRMNative]::GetDlgItem($Dialog, 0x480)
    if ($candidate -ne [IntPtr]::Zero) {
        $className = Get-WindowClassName $candidate
        if ($className -eq 'Edit') { return $candidate }
    }

    # Newer Windows file dialogs can put the Edit control below ComboBoxEx32.
    $children = New-Object 'System.Collections.Generic.List[System.IntPtr]'
    $callback = [PRMNative+EnumChildProc]{
        param([IntPtr]$ChildHandle, [IntPtr]$LParam)
        [void]$children.Add($ChildHandle)
        return $true
    }
    [void][PRMNative]::EnumChildWindows($Dialog, $callback, [IntPtr]::Zero)
    foreach ($child in $children) {
        if ((Get-WindowClassName $child) -eq 'Edit') { return $child }
    }
    if ($candidate -ne [IntPtr]::Zero) { return $candidate }
    return [IntPtr]::Zero
}
function Wait-ForDialogClose([IntPtr]$Dialog, [int]$TelegramProcessId, [int]$TimeoutSeconds = 5) {
    # Do not treat a foreground-window switch as proof that the dialog closed.
    # Some Windows common dialogs remain alive/visible after focus changes.
    $until = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ([DateTime]::UtcNow -lt $until) {
        if (-not [PRMNative]::IsWindow($Dialog)) { return $true }
        if (-not [PRMNative]::IsWindowVisible($Dialog)) { return $true }
        Start-Sleep -Milliseconds 200
    }
    return $false
}
function Get-DialogFileListControl([IntPtr]$Dialog) {
    # Native Windows file dialogs expose the main file list as SysListView32,
    # SHELLDLL_DefView, or (on newer Windows builds) DirectUIHWND.
    $children = New-Object 'System.Collections.Generic.List[System.IntPtr]'
    $callback = [PRMNative+EnumChildProc]{
        param([IntPtr]$ChildHandle, [IntPtr]$LParam)
        [void]$children.Add($ChildHandle)
        return $true
    }
    [void][PRMNative]::EnumChildWindows($Dialog, $callback, [IntPtr]::Zero)

    $best = [IntPtr]::Zero
    $bestScore = [long]0
    foreach ($child in $children) {
        $className = Get-WindowClassName $child
        if ($className -notin @('SysListView32', 'SHELLDLL_DefView', 'DirectUIHWND')) { continue }
        $rect = New-Object PRMNative+RECT
        if (-not [PRMNative]::GetWindowRect($child, [ref]$rect)) { continue }
        $width = [Math]::Max(0, $rect.Right - $rect.Left)
        $height = [Math]::Max(0, $rect.Bottom - $rect.Top)
        $area = [long]$width * [long]$height
        if ($area -lt 10000) { continue }
        $priority = switch ($className) {
            'SysListView32' { 3000000000L }
            'SHELLDLL_DefView' { 2000000000L }
            default { 1000000000L }
        }
        $score = $priority + $area
        if ($score -gt $bestScore) { $bestScore = $score; $best = $child }
    }
    return $best
}

function Click-WindowCenter([IntPtr]$Handle) {
    $rect = New-Object PRMNative+RECT
    if (-not [PRMNative]::GetWindowRect($Handle, [ref]$rect)) { throw 'Не удалось определить область списка файлов в диалоге.' }
    $x = [int](($rect.Left + $rect.Right) / 2)
    $y = [int](($rect.Top + $rect.Bottom) / 2)
    [PRMNative]::Click($x, $y)
}

function Enter-FolderInDialog([IntPtr]$Dialog, [string]$FolderPath) {
    if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) { throw "Папка рендеров не найдена: $FolderPath" }
    if (-not [PRMNative]::Activate($Dialog)) { throw 'Не удалось активировать окно выбора файлов Telegram.' }
    Start-Sleep -Milliseconds 300

    $edit = Get-DialogEditControl $Dialog
    if ($edit -eq [IntPtr]::Zero) { throw 'Не удалось найти поле «Имя файла» в окне Telegram Desktop.' }

    $editRect = New-Object PRMNative+RECT
    if ([PRMNative]::GetWindowRect($edit, [ref]$editRect)) {
        [PRMNative]::Click([int](($editRect.Left + $editRect.Right) / 2), [int](($editRect.Top + $editRect.Bottom) / 2))
    } else { [void][PRMNative]::SetFocus($edit) }
    Send-Key '^a'
    # No trailing slash: Windows common dialogs reliably interpret a directory path in the File name field this way.
    $folderForDialog = [IO.Path]::GetFullPath($FolderPath).TrimEnd([char[]]@([char]92, [char]47))
    Paste-Text $folderForDialog
    Write-Log ("Folder path entered in File name field: {0}" -f $folderForDialog)
    Set-Status ("PROGRESS|Окно выбора файлов: открываю папку " + $folderForDialog)
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 1800

    if (-not [PRMNative]::IsWindow($Dialog) -or -not [PRMNative]::IsWindowVisible($Dialog)) {
        throw 'Окно выбора файлов закрылось после ввода пути папки; не удалось перейти к списку изображений.'
    }
    if (-not [PRMNative]::Activate($Dialog)) { throw 'Окно выбора файлов потеряло фокус после перехода в папку.' }
    Start-Sleep -Milliseconds 300
}

function Select-AllFilesInDialog([IntPtr]$Dialog, [int]$TelegramProcessId) {
    if (-not [PRMNative]::Activate($Dialog)) { throw 'Не удалось вернуть фокус окну со списком файлов.' }
    $dialogRect = Get-WindowBounds $Dialog
    $width = $dialogRect.Right - $dialogRect.Left
    $height = $dialogRect.Bottom - $dialogRect.Top
    # Click in the central file-list pane (not the filename field or left navigation tree).
    $x = [int]($dialogRect.Left + ($width * 0.62))
    $y = [int]($dialogRect.Top + ($height * 0.55))
    [PRMNative]::Click($x, $y)
    Start-Sleep -Milliseconds 250
    Send-Key '^a'
    Start-Sleep -Milliseconds 500
    Set-Status "PROGRESS|Выделяю все изображения в папке..."
    Write-Log 'Ctrl+A sent while focus is in the central file-list pane.'

    # Enter activates the selected files in the standard Windows Open dialog.
    Send-Key '{ENTER}'
    if (Wait-ForDialogClose $Dialog $TelegramProcessId 15) { return }

    # Fallback: use the common dialog's Open button (IDOK).
    $openButton = [PRMNative]::GetDlgItem($Dialog, 1)
    if ($openButton -ne [IntPtr]::Zero) {
        [void][PRMNative]::SendMessage($openButton, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    if (Wait-ForDialogClose $Dialog $TelegramProcessId 8) { return }
    throw 'Окно выбора файлов осталось открытым после выделения и подтверждения. Смотрите PostRenderManager.log.'
}

function Get-TelegramAutomationRoots($Process, [IntPtr]$MainTelegramHandle) {
    $roots = New-Object 'System.Collections.Generic.List[System.Windows.Automation.AutomationElement]'
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $pidCondition = [System.Windows.Automation.PropertyCondition]::new(
            [System.Windows.Automation.AutomationElement]::ProcessIdProperty,
            [int]$Process.Id
        )
        $topWindows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
            [System.Windows.Automation.TreeScope]::Children,
            $pidCondition
        )
        foreach ($window in $topWindows) { [void]$roots.Add($window) }
    } catch {
        Write-Log ('UIA top-level window enumeration failed: ' + $_.Exception.Message)
    }
    if ($MainTelegramHandle -ne [IntPtr]::Zero) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
            $mainRoot = [System.Windows.Automation.AutomationElement]::FromHandle($MainTelegramHandle)
            if ($null -ne $mainRoot) { [void]$roots.Add($mainRoot) }
        } catch {
            Write-Log ('UIA main window root failed: ' + $_.Exception.Message)
        }
    }
    return $roots
}

function Get-SendAsFilesCandidates($Process, [IntPtr]$MainTelegramHandle) {
    $sendAsFilePattern = '(?i)(send\s+as\s+(files?|documents?)|send\s+without\s+compression|отправить\s+как\s+(файл|файлы|документ|документы)|отправить\s+без\s+сжатия)'
    $roots = Get-TelegramAutomationRoots $Process $MainTelegramHandle
    $found = New-Object 'System.Collections.Generic.List[object]'
    $seen = @{}

    foreach ($root in $roots) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
            $all = $root.FindAll(
                [System.Windows.Automation.TreeScope]::Descendants,
                [System.Windows.Automation.Condition]::TrueCondition
            )
            foreach ($element in $all) {
                function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                    $name = [string]$element.Current.Name
                    if ([string]::IsNullOrWhiteSpace($name) -or $name -notmatch $sendAsFilePattern) { continue }

                    # The visible text may be exposed as a Text element while the
                    # actual checkbox is its parent. Walk upward to find CheckBox
                    # or TogglePattern rather than assuming the label itself toggles.
                    $target = $element
                    $targetType = [string]$target.Current.ControlType.ProgrammaticName
                    $hasToggle = $false
                    for ($depth = 0; $depth -lt 5; $depth++) {
                        $probe = $null
                        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $hasToggle = $target.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$probe) } catch { $hasToggle = $false }
                        $targetType = [string]$target.Current.ControlType.ProgrammaticName
                        if ($hasToggle -or $targetType -eq 'ControlType.CheckBox') { break }
                        $parent = $null
                        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $parent = [System.Windows.Automation.TreeWalker]::ControlViewWalker.GetParent($target) } catch { }
                        if ($null -eq $parent) { break }
                        $target = $parent
                    }

                    $labelBounds = $element.Current.BoundingRectangle
                    $targetBounds = $target.Current.BoundingRectangle
                    if ($targetBounds.IsEmpty -or $targetBounds.Width -le 0 -or $targetBounds.Height -le 0) {
                        $targetBounds = $labelBounds
                    }
                    $autoId = ''
                    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $autoId = [string]$target.Current.AutomationId } catch { }
                    $key = '{0}|{1}|{2}|{3}' -f $name, $targetType, $autoId, [int]$targetBounds.Left
                    if ($seen.ContainsKey($key)) { continue }
                    $seen[$key] = $true

                    $priority = 0
                    if ($targetType -eq 'ControlType.CheckBox') { $priority += 100 }
                    if ($hasToggle) { $priority += 50 }
                    Write-Log ("Send-as-files UIA match: name='{0}', targetType='{1}', togglePattern={2}, automationId='{3}', bounds=({4},{5},{6},{7})" -f $name, $targetType, $hasToggle, $autoId, $targetBounds.Left, $targetBounds.Top, $targetBounds.Width, $targetBounds.Height)
                    [void]$found.Add([pscustomobject]@{
                        Element = $target
                        LabelElement = $element
                        Name = $name
                        ControlType = $targetType
                        HasToggle = $hasToggle
                        Priority = $priority
                    })
                } catch {
                    Write-Log ('Could not inspect a Telegram UIA element: ' + $_.Exception.Message)
                }
            }
        } catch {
            Write-Log ('UIA descendant scan failed: ' + $_.Exception.Message)
        }
    }
    return @($found | Sort-Object -Property Priority -Descending)
}

function Get-TelegramCheckboxState($Candidate) {
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $toggle = $null
        if ($Candidate.Element.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$toggle)) {
            $state = $toggle.Current.ToggleState
            if ($state -eq [System.Windows.Automation.ToggleState]::On) { return 'On' }
            if ($state -eq [System.Windows.Automation.ToggleState]::Off) { return 'Off' }
            return 'Indeterminate'
        }
    } catch { }
    # Some Telegram builds expose a legacy accessible state instead of TogglePattern.
    function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
        $legacy = $null
        if ($Candidate.Element.TryGetCurrentPattern([System.Windows.Automation.LegacyIAccessiblePattern]::Pattern, [ref]$legacy)) {
            $legacyState = [int]$legacy.Current.State
            if (($legacyState -band 0x10) -ne 0) { return 'On' } # STATE_SYSTEM_CHECKED
            return 'Off'
        }
    } catch { }
    return 'Unknown'
}

function Get-CandidateClickPoint($Candidate, [bool]$PreferCheckbox) {
    $rect = $null
    if ($PreferCheckbox) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $rect = $Candidate.Element.Current.BoundingRectangle } catch { }
    }
    if ($null -eq $rect -or $rect.IsEmpty -or $rect.Width -le 0 -or $rect.Height -le 0) {
        function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try { $rect = $Candidate.LabelElement.Current.BoundingRectangle } catch { }
    }
    if ($null -eq $rect -or $rect.IsEmpty -or $rect.Width -le 0 -or $rect.Height -le 0) { return $null }
    return [pscustomobject]@{
        X = [int]($rect.Left + ($rect.Width / 2))
        Y = [int]($rect.Top + ($rect.Height / 2))
        Left = [int]$rect.Left
        Top = [int]$rect.Top
        Width = [int]$rect.Width
        Height = [int]$rect.Height
    }
}

function Set-TelegramSendAsFiles($Process, [IntPtr]$MainTelegramHandle) {
    # Telegram's "Send as files" checkbox lives in the media-group preview
    # window, not in the Windows file picker. UIA can expose its label separately
    # from the real checkbox, so try parent CheckBox, TogglePattern, then a real
    # mouse click on the visible label/control and re-query the state.
    Set-Status 'PROGRESS|Включаю «Отправить как файлы» в окне предпросмотра Telegram...'
    Start-Sleep -Milliseconds 700
    $candidates = @(Get-SendAsFilesCandidates $Process $MainTelegramHandle)
    if ($candidates.Count -eq 0) {
        throw 'Не удалось найти флажок «Отправить как файлы» в окне предпросмотра Telegram. Проверьте, что открыто окно с выбранными изображениями.'
    }

    foreach ($candidate in $candidates) {
        $state = Get-TelegramCheckboxState $candidate
        Write-Log ("Send-as-files initial state: name='{0}', type='{1}', state='{2}'" -f $candidate.Name, $candidate.ControlType, $state)
        if ($state -eq 'On') {
            Set-Status 'PROGRESS|«Отправить как файлы» уже включено.'
            return $true
        }

        # First use the actual TogglePattern, if this Telegram build exposes it.
        if ($state -eq 'Off') {
            function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
                $toggle = $null
                if ($candidate.Element.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$toggle)) {
                    $toggle.Toggle()
                    Write-Log 'Requested TogglePattern.Toggle() for Send as files.'
                    Start-Sleep -Milliseconds 500
                }
            } catch {
                Write-Log ('TogglePattern.Toggle failed: ' + $_.Exception.Message)
            }
            $fresh = @(Get-SendAsFilesCandidates $Process $MainTelegramHandle)
            foreach ($item in $fresh) {
                $freshState = Get-TelegramCheckboxState $item
                if ($freshState -eq 'On') {
                    Set-Status 'PROGRESS|Флажок «Отправить как файлы» включён и проверен.'
                    Write-Log 'Verified Send as files ON after TogglePattern.'
                    return $true
                }
            }
        }

        # Fallback: physically click the visible checkbox/label. Clicking the
        # text itself toggles Qt/Telegram checkboxes even when UIA only exposes Text.
        $point = Get-CandidateClickPoint $candidate ($candidate.ControlType -eq 'ControlType.CheckBox')
        if ($null -ne $point) {
            [PRMNative]::Click($point.X, $point.Y)
            Write-Log ("Physical click sent to Send as files label/control at ({0},{1})." -f $point.X, $point.Y)
            Start-Sleep -Milliseconds 650
        } else {
            Write-Log 'No usable UIA bounding rectangle for Send as files label/control.'
        }

        $fresh = @(Get-SendAsFilesCandidates $Process $MainTelegramHandle)
        $freshStates = @($fresh | ForEach-Object { Get-TelegramCheckboxState $_ })
        if ($freshStates -contains 'On') {
            Set-Status 'PROGRESS|Флажок «Отправить как файлы» включён и проверен.'
            Write-Log 'Verified Send as files ON after physical label/control click.'
            return $true
        }

        # If UIA exposes a separate label only, click the checkbox square just
        # to its left (Telegram's preview layout places the square before the text).
        $labelPoint = Get-CandidateClickPoint $candidate $false
        if ($null -ne $labelPoint -and $candidate.ControlType -ne 'ControlType.CheckBox') {
            $boxX = [Math]::Max(1, $labelPoint.Left - 22)
            $boxY = $labelPoint.Y
            [PRMNative]::Click($boxX, $boxY)
            Write-Log ("Fallback physical click sent to checkbox square left of label at ({0},{1})." -f $boxX, $boxY)
            Start-Sleep -Milliseconds 650
            $fresh = @(Get-SendAsFilesCandidates $Process $MainTelegramHandle)
            $freshStates = @($fresh | ForEach-Object { Get-TelegramCheckboxState $_ })
            if ($freshStates -contains 'On') {
                Set-Status 'PROGRESS|Флажок «Отправить как файлы» включён и проверен.'
                Write-Log 'Verified Send as files ON after checkbox-square click.'
                return $true
            }
        }

        if (($freshStates -contains 'Off') -and $freshStates.Count -gt 0) {
            Write-Log ("Send as files still reports OFF after UIA and physical clicks. States: {0}" -f ($freshStates -join ','))
            continue
        }

        # Some Telegram builds do not publish Toggle/Legacy state at all. In
        # that case the label/control click above is the only supported signal;
        # proceed instead of blocking forever on an inaccessible state property.
        if ($null -ne $point -or $null -ne $labelPoint) {
            Write-Log 'Telegram UIA does not expose checkbox state; physical click was issued to the actual Send as files label/control. Proceeding.'
            Set-Status 'PROGRESS|Флажок «Отправить как файлы» нажат; эта сборка Telegram не предоставляет состояние через UI Automation.'
            return $true
        }
    }

    throw 'Не удалось включить «Отправить как файлы». UI Automation сообщил, что флажок остался выключенным.'
}
function Send-FolderBatch($Process, [string]$FolderPath, [string[]]$ExpectedFiles, [int]$BatchIndex, [int]$BatchCount) {
    $allFiles = @(Get-ChildItem -LiteralPath $FolderPath -File -ErrorAction Stop | Sort-Object Name)
    if ($allFiles.Count -eq 0) { throw "Папка не содержит файлов: $FolderPath" }

    $supportedExtensions = @('.jpg', '.jpeg', '.png', '.tif', '.tiff', '.exr', '.cxr')
    $renderFiles = @($allFiles | Where-Object { $supportedExtensions -contains $_.Extension.ToLowerInvariant() })
    if ($renderFiles.Count -eq 0) { throw "В папке нет поддерживаемых файлов рендеринга: $FolderPath" }
    foreach ($expected in $ExpectedFiles) {
        if (-not (Test-Path -LiteralPath $expected -PathType Leaf)) { throw "Файл из списка Batch Render не найден: $expected" }
    }

    Write-Log ("Folder batch {0}/{1}: folder='{2}', render files={3}" -f $BatchIndex, $BatchCount, $FolderPath, $renderFiles.Count)
    Set-Status ("PROGRESS|Папка {0}/{1}: найдено {2} изображений. Открываю Telegram..." -f $BatchIndex, $BatchCount, $renderFiles.Count)

    $mainHandle = Activate-Telegram $Process
    Set-Status "PROGRESS|Открываю окно прикрепления файлов (Ctrl+O)..."
    Send-Key '^o'
    $dialog = Get-OpenFileDialog -TimeoutSeconds 20 -TelegramProcessId $Process.Id
    if ($dialog -eq [IntPtr]::Zero) { throw 'Telegram не открыл окно выбора файлов после Ctrl+O. Проверьте, что открыт нужный чат и окно Telegram не заблокировано.' }

    Write-Log ("Attach dialog detected. Title='{0}', Folder='{1}'" -f (Get-WindowCaption $dialog), $FolderPath)
    Set-Status ("PROGRESS|Окно Telegram найдено. Перехожу в папку рендеров...")
    Enter-FolderInDialog $dialog $FolderPath
    Select-AllFilesInDialog $dialog $Process.Id

    # Ensure uncompressed document/file mode before accepting Telegram's preview.
    Start-Sleep -Milliseconds 900
    [void](Set-TelegramSendAsFiles $Process $mainHandle)

    # After the file picker closes Telegram may show a separate media-preview window.
    # Do NOT activate the main Telegram window here: that steals focus from the preview.
    Start-Sleep -Milliseconds 1800
    $fg = [PRMNative]::GetForegroundWindow()
    [uint32]$fgPid = 0
    if ($fg -ne [IntPtr]::Zero) { [void][PRMNative]::GetWindowThreadProcessId($fg, [ref]$fgPid) }
    if ($fgPid -ne [uint32]$Process.Id) {
        Write-Log ("Foreground after file selection belongs to PID {0}, expected Telegram PID {1}; restoring main window." -f $fgPid, $Process.Id)
        [void][PRMNative]::Activate($mainHandle)
        Start-Sleep -Milliseconds 400
    } else {
        Write-Log ("Keeping Telegram foreground window '{0}' (HWND={1}) for media preview confirmation." -f (Get-WindowCaption $fg), $fg)
    }
    Set-Status ("PROGRESS|Файлы выбраны. Подтверждаю отправку пакета {0}/{1}..." -f $BatchIndex, $BatchCount)
    Send-Key '{ENTER}'

    $totalBytes = [long]0
    foreach ($file in $renderFiles) { $totalBytes += [long]$file.Length }
    $estimated = [Math]::Ceiling($totalBytes / 5MB)
    $wait = [Math]::Max($UploadBaseDelaySeconds, [Math]::Min(300, $UploadBaseDelaySeconds + $estimated * 3))
    Write-Log ("Confirmed folder batch with {0} render files ({1} MB); upload wait={2}s" -f $renderFiles.Count, [Math]::Round($totalBytes / 1MB, 1), $wait)
    Set-Status ("PROGRESS|Пакет отправлен в Telegram. Ожидаю загрузку файлов: {0} сек." -f $wait)
    Start-Sleep -Seconds $wait
    return $renderFiles.Count
}

function Send-ChatTextMessage($Process, [string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $h = Activate-Telegram $Process
    Start-Sleep -Milliseconds 200
    [void](Focus-MessageComposer $Process $h)
    Paste-Text $Text
    Start-Sleep -Milliseconds 150
    Send-Key '{ENTER}'
    Start-Sleep -Milliseconds 450
}

try {
    Set-Status ("PROGRESS|Запущен компонент Telegram Desktop. Режим: $Mode")
    if ([string]::IsNullOrWhiteSpace($TargetChatName)) { throw 'Не указано название чата. Введите точное название в Batch-Render Manager.' }
    if ($TargetChatName.Contains("`r") -or $TargetChatName.Contains("`n")) { throw 'Название чата должно быть одной строкой.' }
    Write-Log "Mode=$Mode; TargetChat='$TargetChatName'"
    Set-Status "PROGRESS|Проверяю запущенный Telegram Desktop..."
    $telegram = Get-TelegramWindow
    $telegramHandle = Activate-Telegram $telegram
    Write-Log ("Telegram activated/restored: pid={0}, hwnd={1}, title='{2}'" -f $telegram.Id, $telegramHandle, $telegram.MainWindowTitle)

    switch ($Mode) {
        'OpenChat' {
            [void](Open-TargetChat $telegram)
            Set-Status "SUCCESS|Открыт первый результат поиска для чата '$TargetChatName'. Проверьте его название в Telegram Desktop."
        }
        'Test' {
            Send-TestMessage $telegram
            Set-Status "SUCCESS|Тестовое сообщение отправлено в найденный чат '$TargetChatName'. Проверьте результат в Telegram Desktop."
        }
        'Send' {
            if ([string]::IsNullOrWhiteSpace($ManifestPath) -or -not (Test-Path -LiteralPath $ManifestPath)) { throw 'Не найден список файлов текущего Batch Render.' }
            $rawLines = @(Get-Content -LiteralPath $ManifestPath -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($rawLines.Count -eq 0) { throw 'Список файлов пуст.' }

            $hasGroups = ($rawLines | Where-Object { $_.StartsWith('GROUP|') }).Count -gt 0
            if (-not $hasGroups) {
                $validFiles = $rawLines
                foreach ($path in $validFiles) {
                    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Файл из списка Batch Render не найден: $path" }
                    if ((Get-Item -LiteralPath $path).Length -le 0) { throw "Файл пустой: $path" }
                }

                [void](Open-TargetChat $telegram)
                $folderGroups = @($validFiles | Group-Object { [IO.Path]::GetDirectoryName($_) })
                $sentCount = 0
                for ($i = 0; $i -lt $folderGroups.Count; $i++) {
                    $folderPath = [string]$folderGroups[$i].Name
                    $folderExpected = @($folderGroups[$i].Group | ForEach-Object { [string]$_ })
                    $sentCount += Send-FolderBatch $telegram $folderPath $folderExpected ($i + 1) $folderGroups.Count
                }
                Set-Status "SUCCESS|Отправка пакетов с файлами рендеров выполнена. Проверьте завершение загрузки в Telegram Desktop."
            } else {
                # Группировка по комнатам: GROUP|<Название комнаты>|<Путь к файлу>
                $orderedGroups = New-Object System.Collections.Generic.List[object]
                $groupMap = @{}
                foreach ($line in $rawLines) {
                    if ($line.StartsWith('GROUP|')) {
                        $parts = $line.Split('|', 3)
                        if ($parts.Count -lt 3) { continue }
                        $gName = $parts[1].Trim()
                        $fPath = $parts[2].Trim()
                    } else {
                        $gName = ''
                        $fPath = $line
                    }
                    if (-not (Test-Path -LiteralPath $fPath -PathType Leaf)) { throw "Файл из списка Batch Render не найден: $fPath" }
                    if ((Get-Item -LiteralPath $fPath).Length -le 0) { throw "Файл пустой: $fPath" }
                    if (-not $groupMap.ContainsKey($gName)) {
                        $list = New-Object System.Collections.Generic.List[string]
                        $groupMap[$gName] = $list
                        $orderedGroups.Add([PSCustomObject]@{ Name = $gName; Files = $list })
                    }
                    $groupMap[$gName].Add($fPath)
                }

                [void](Open-TargetChat $telegram)
                $tmpStageRoot = Join-Path ([IO.Path]::GetTempPath()) ('CL_tg_batch_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
                New-Item -ItemType Directory -Path $tmpStageRoot -Force | Out-Null
                try {
                    $totalGroups = $orderedGroups.Count
                    for ($gi = 0; $gi -lt $totalGroups; $gi++) {
                        $grp = $orderedGroups[$gi]
                        $gTitle = [string]$grp.Name
                        $gFiles = @($grp.Files)
                        if ($gFiles.Count -eq 0) { continue }

                        if (-not [string]::IsNullOrWhiteSpace($gTitle)) {
                            Set-Status ("PROGRESS|Отправляю подпись комнаты ({0}/{1}): {2}" -f ($gi + 1), $totalGroups, $gTitle)
                            Send-ChatTextMessage $telegram $gTitle
                        }

                        # Telegram отправляет до 10 файлов в одной пачке
                        $chunkSize = 10
                        $chunkCount = [int][Math]::Ceiling($gFiles.Count / [double]$chunkSize)
                        for ($ci = 0; $ci -lt $chunkCount; $ci++) {
                            $start = $ci * $chunkSize
                            $end = [Math]::Min($gFiles.Count - 1, $start + $chunkSize - 1)
                            $chunk = @($gFiles[$start..$end])
                            $chunkDir = Join-Path $tmpStageRoot ("g{0}_c{1}" -f $gi, $ci)
                            New-Item -ItemType Directory -Path $chunkDir -Force | Out-Null
                            $stagedPaths = @()
                            foreach ($srcFile in $chunk) {
                                $dstFile = Join-Path $chunkDir ([IO.Path]::GetFileName($srcFile))
                                if (Test-Path -LiteralPath $dstFile) {
                                    $dstFile = Join-Path $chunkDir (([Guid]::NewGuid().ToString('N').Substring(0, 4)) + '_' + [IO.Path]::GetFileName($srcFile))
                                }
                                try {
                                    New-Item -ItemType HardLink -Path $dstFile -Target $srcFile -ErrorAction Stop | Out-Null
                                } catch {
                                    Copy-Item -LiteralPath $srcFile -Destination $dstFile -Force
                                }
                                $stagedPaths += $dstFile
                            }
                            [void](Send-FolderBatch $telegram $chunkDir $stagedPaths ($gi + 1) $totalGroups)
                        }
                    }
                } finally {
                    try { if (Test-Path -LiteralPath $tmpStageRoot) { Remove-Item -LiteralPath $tmpStageRoot -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
                }
                Set-Status ("SUCCESS|Отправлено комнат: {0}. Проверьте завершение загрузки в Telegram Desktop." -f $orderedGroups.Count)
            }
        }
    }
    exit 0
}
catch {
    $message = $_.Exception.Message -replace '[\r\n\|]+', ' '
    Write-Log ("ERROR: " + $_.ToString())
    Set-Status ('ERROR|' + $message)
    exit 1
}
