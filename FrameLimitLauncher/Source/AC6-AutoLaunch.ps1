# Armored Core VI automatic launcher: reads the primary display, sets the frame limit and a
# borderless graphics config, then starts the game. Both modes run WITHOUT the anti-cheat.
# Run ONLY through one of the two "Launch AC6" .cmd files beside this script.
#   -Mode Regular -> solo, offline: armoredcore6.exe started directly
#   -Mode Coop    -> ac6_for_coop_launcher.exe (Yui's co-op mod)
#   -DryRun       -> report what WOULD change; writes nothing, launches nothing
#   -NoLaunch     -> apply the config, but do not start the game
#   -NoVrr        -> your screen has no VRR (G-Sync/FreeSync): limit to the refresh rate itself
# The official online game is started from Steam as usual. It is never touched: the frame limit
# is not applied when the anti-cheat is running.
# Frame limit: the game's 120 FPS setting is a fixed time step in memory. After the game starts,
# that step is replaced by the wanted one (idea: Kel-Kay/Armored-Core-6-FPS-Unlock on GitHub).
# Nothing on disk is changed, so a restart of the game undoes it.
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Regular', 'Coop')]
    [string]$Mode,
    [switch]$DryRun,
    [switch]$NoLaunch,
    [switch]$NoVrr
)

$ErrorActionPreference = 'Stop'
$gameDir = $PSScriptRoot
$logPath = Join-Path $gameDir 'AC6-AutoLaunch.log'
$gameExe = Join-Path $gameDir 'armoredcore6.exe'
$coopExe = Join-Path $gameDir 'ac6_for_coop_launcher.exe'
$coopDll = Join-Path $gameDir 'AC6Coop\ac6_coop.dll'
$steamAppId = '1888160'
$graphicsPath = Join-Path $env:APPDATA 'ArmoredCore6\GraphicsConfig.xml'
$graphicsBackup = "$graphicsPath.before-autolaunch.bak"

# The game's own frame-rate choices, in menu order (GraphicsConfig.xml <FpsType>).
$fpsTypes = @(
    @{ Name = 'Type3'; Fps = 120 }
    @{ Name = 'Type2'; Fps = 90 }
    @{ Name = 'Type1'; Fps = 60 }
    @{ Name = 'Type0'; Fps = 30 }
)

function Write-ACLog([string]$Message) {
    $entry = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    if ($DryRun) { $entry = '[dry-run] ' + $entry }
    Write-Host $entry
    if (-not $DryRun) { Add-Content -LiteralPath $logPath -Value $entry -Encoding UTF8 }
}

# Replace the text of exactly one <Tag>...</Tag> element, leaving everything else alone.
function Set-XmlTagText([string]$Text, [string]$Tag, [string]$Value) {
    $t = [regex]::Escape($Tag)
    $pattern = "(?<open><$t>)(?<val>[^<]*)(?<close></$t>)"
    if ([regex]::Matches($Text, $pattern).Count -ne 1) {
        throw "GraphicsConfig.xml must contain exactly one <$Tag> element."
    }
    $evaluator = [System.Text.RegularExpressions.MatchEvaluator]{
        param($m) $m.Groups['open'].Value + $Value + $m.Groups['close'].Value
    }
    return [regex]::Replace($Text, $pattern, $evaluator)
}
function Get-XmlTagText([string]$Text, [string]$Tag) {
    $m = [regex]::Match($Text, "<$([regex]::Escape($Tag))>([^<]*)</$([regex]::Escape($Tag))>")
    if ($m.Success) { return $m.Groups[1].Value } else { return $null }
}

# GraphicsConfig.xml is UTF-16 LE. Keep the encoding and the byte-order mark as found.
function Read-Utf16File([string]$Path) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasBom = ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE)
    $enc = New-Object System.Text.UnicodeEncoding($false, $false)
    if ($hasBom) { $text = $enc.GetString($bytes, 2, $bytes.Length - 2) }
    else { $text = $enc.GetString($bytes) }
    return @{ Text = $text; Bom = $hasBom }
}
function Write-Utf16File([string]$Path, [string]$Text, [bool]$Bom) {
    $enc = New-Object System.Text.UnicodeEncoding($false, $false)
    $body = $enc.GetBytes($Text)
    if ($Bom) { $bytes = [byte[]](@(0xFF, 0xFE) + $body) } else { $bytes = $body }
    [System.IO.File]::WriteAllBytes($Path, $bytes)
}

try {
    if (Get-Process -Name 'armoredcore6' -ErrorAction SilentlyContinue) {
        if (-not $DryRun) { throw 'Armored Core VI is already running. Exit the game before changing the display mode or settings.' }
        Write-ACLog 'Note: the game is running. A real launch would stop here.'
    }
    $needed = @($gameExe)
    if ($Mode -eq 'Coop') { $needed += @($coopExe, $coopDll) }
    foreach ($file in $needed) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing file: $file" }
    }
    if (-not (Test-Path -LiteralPath $graphicsPath -PathType Leaf)) {
        throw "Missing $graphicsPath. Start the game once normally to create its graphics settings."
    }

    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ACDisplayMode {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields;
        public int dmPositionX, dmPositionY;
        public int dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight;
        public int dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType;
        public int dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE mode);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool EnumDisplayDevices(string deviceName, uint deviceNum,
        ref DISPLAY_DEVICE displayDevice, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE mode,
        IntPtr hwnd, uint flags, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
}
'@

    # Per-monitor DPI awareness first, so every size below is in physical pixels.
    try { [void][ACDisplayMode]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch { }
    Add-Type -AssemblyName System.Windows.Forms

    function New-DevMode {
        $d = New-Object ACDisplayMode+DEVMODE
        $d.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($d)
        return $d
    }
    function Get-CurrentMode([string]$Device) {
        $d = New-DevMode
        if (-not [ACDisplayMode]::EnumDisplaySettings($Device, -1, [ref]$d)) {
            throw "Could not read Windows display mode for $Device."
        }
        return @{ W = [int]$d.dmPelsWidth; H = [int]$d.dmPelsHeight; Hz = [int]$d.dmDisplayFrequency }
    }

    # The game opens its borderless window on the Windows primary display.
    $primary = [System.Windows.Forms.Screen]::PrimaryScreen
    $target = $primary.DeviceName
    $now = Get-CurrentMode $target
    Write-ACLog ('Current mode of {0}: {1}x{2} @ {3} Hz' -f $target, $now.W, $now.H, $now.Hz)

    $w = $now.W; $h = $now.H; $hz = $now.Hz
    if ($hz -lt 24 -or $w -lt 640 -or $h -lt 480) { throw "Invalid display mode: ${w}x${h} @ $hz Hz" }

    # Nominal refresh rate (drivers report 143 for 144 Hz, 119 for 120 Hz, and so on).
    $rate = $hz
    foreach ($known in 60, 75, 90, 100, 120, 144, 165, 180, 200, 240, 360) {
        if ([Math]::Abs($hz - $known) -le 1) { $rate = $known; break }
    }
    # Above 60 Hz the screen is taken to have VRR, so the limit is a few FPS under the refresh rate.
    # With -NoVrr it is the refresh rate. 60 Hz and below: the game's own setting.
    $limit = 0
    if ($rate -gt 60) {
        $limit = if ($NoVrr) { $rate } elseif ($rate -le 150) { $rate - 3 } else { $rate - 7 }
        $choice = $fpsTypes[0]
        Write-ACLog ('Frame limit: {0} FPS (display {1}x{2} @ {3} Hz)' -f $limit, $w, $h, $hz)
    } else {
        $choice = $fpsTypes | Where-Object { $_.Fps -le $rate } | Select-Object -First 1
        if (-not $choice) { $choice = $fpsTypes[-1] }
        Write-ACLog ("Frame rate: {0} FPS, the game's own setting (display {1}x{2} @ {3} Hz)" -f $choice.Fps, $w, $h, $hz)
    }

    # --- Graphics config: frame rate + borderless at the desktop resolution ---
    $wanted = [ordered]@{
        'ScreenMode' = 'BORDERLESS'
        'FpsType' = $choice.Name
        'Resolution-BorderlessScreenWidth' = [string]$w
        'Resolution-BorderlessScreenHeight' = [string]$h
    }
    $g = Read-Utf16File $graphicsPath
    $newGfx = $g.Text
    foreach ($tag in $wanted.Keys) {
        Write-ACLog ('GraphicsConfig {0}: {1} -> {2}' -f $tag, (Get-XmlTagText $g.Text $tag), $wanted[$tag])
        $newGfx = Set-XmlTagText $newGfx $tag $wanted[$tag]
    }
    $xmlCheck = New-Object System.Xml.XmlDocument
    $xmlCheck.LoadXml($newGfx)   # throws if the edit produced invalid XML

    if ($DryRun) {
        Write-ACLog ('Mode: {0}. Dry run finished. Nothing was changed and the game was not started.' -f $Mode)
        exit 0
    }

    # Back up once, write only when something changes, then read it back.
    if (-not (Test-Path -LiteralPath $graphicsBackup)) { Copy-Item -LiteralPath $graphicsPath -Destination $graphicsBackup }
    if ($newGfx -cne $g.Text) { Write-Utf16File $graphicsPath $newGfx $g.Bom }
    $chk = Read-Utf16File $graphicsPath
    $xmlCheck.LoadXml($chk.Text)
    foreach ($tag in $wanted.Keys) {
        if ((Get-XmlTagText $chk.Text $tag) -cne $wanted[$tag]) { throw "GraphicsConfig.xml readback did not match for $tag." }
    }
    Write-ACLog 'Config verified: frame rate and borderless size written and read back.'

    if ($NoLaunch) {
        Write-ACLog 'NoLaunch: settings applied, game not started.'
        exit 0
    }

    if (Get-Process -Name 'start_protected_game' -ErrorAction SilentlyContinue) {
        throw 'The official online version is starting. Close it first.'
    }
    if (-not (Get-Process -Name 'steam' -ErrorAction SilentlyContinue)) {
        throw 'Steam is not running. Open Steam, sign in, then try again.'
    }
    # Telling the game its Steam number stops it from restarting itself through Steam.
    $env:SteamAppId = $steamAppId
    $env:SteamGameId = $steamAppId
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = if ($Mode -eq 'Coop') { $coopExe } else { $gameExe }
    $startInfo.WorkingDirectory = $gameDir
    $startInfo.UseShellExecute = $false
    $launched = [System.Diagnostics.Process]::Start($startInfo)
    Write-ACLog ('Started: {0} | PID: {1}' -f (Split-Path $startInfo.FileName -Leaf), $launched.Id)

    # Replace the time step once the game has been up for 5 seconds, then confirm it is still
    # there 5 seconds later. Exactly one match is required, or nothing is written.
    if ($limit -gt 0) {
        Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
public static class ACLimit {
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadProcessMemory(IntPtr h, IntPtr at, byte[] buf, IntPtr size, out IntPtr done);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool WriteProcessMemory(IntPtr h, IntPtr at, byte[] buf, IntPtr size, out IntPtr done);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualProtectEx(IntPtr h, IntPtr at, IntPtr size, uint protect, out uint old);
    // mov [rbx+18h],step / jmp +0Bh / mov [rbx+18h],step   (0 = a byte of the step itself)
    static readonly int[] Shape = { 0xC7,0x43,0x18, -1,-1,-1,-1, 0xEB,0x0B, 0xC7,0x43,0x18, -1,-1,-1,-1 };
    static byte[] Read(IntPtr h, IntPtr at, int size) {
        byte[] b = new byte[size]; IntPtr n;
        return ReadProcessMemory(h, at, b, (IntPtr)size, out n) && (int)n == size ? b : null;
    }
    static bool Fits(byte[] b, int i, byte[] step) {
        for (int k = 0; k < Shape.Length; k++) if (Shape[k] >= 0 && b[i + k] != Shape[k]) return false;
        for (int k = 0; k < 4; k++) if (b[i + 3 + k] != step[k] || b[i + 12 + k] != step[k]) return false;
        return true;
    }
    static long Find(IntPtr h, long start, int size, byte[] step, out int count) {
        count = 0; long found = 0; const int Chunk = 1 << 20; int extra = Shape.Length - 1;
        for (long o = 0; o < size; o += Chunk) {
            int want = (int)Math.Min(Chunk + extra, size - o); byte[] b = Read(h, (IntPtr)(start + o), want);
            if (b == null) {   // part of this block cannot be read: go page by page
                b = new byte[want];
                for (int p = 0; p < want; p += 4096) { int len = Math.Min(4096, want - p); byte[] q = Read(h, (IntPtr)(start + o + p), len); if (q != null) Buffer.BlockCopy(q, 0, b, p, len); }
            }
            for (int i = 0; i + Shape.Length <= b.Length && i < Chunk; i++) if (b[i] == 0xC7 && Fits(b, i, step)) { count++; found = start + o + i; }
        }
        return found;
    }
    static long place; static byte[] wanted;
    public static string Apply(int pid, int fps) {
        if (fps < 30 || fps > 360) return "limit out of range";
        ProcessModule m = Process.GetProcessById(pid).MainModule;
        IntPtr h = OpenProcess(0x0438, false, pid);   // query, read, write, change protection
        if (h == IntPtr.Zero) return "could not open the game (code " + Marshal.GetLastWin32Error() + ")";
        try {
            int count; byte[] stock = BitConverter.GetBytes(0x3C088889);   // 1/120 second
            byte[] step = BitConverter.GetBytes(1.0f / fps);
            long at = Find(h, (long)m.BaseAddress, m.ModuleMemorySize, stock, out count);
            if (count != 1) return "the 120 FPS step was found " + count + " times, expected 1. The game was probably updated";
            uint old, unused; IntPtr n; bool ok = true;
            if (!VirtualProtectEx(h, (IntPtr)at, (IntPtr)Shape.Length, 0x40, out old)) return "could not unlock the memory (code " + Marshal.GetLastWin32Error() + ")";
            foreach (int off in new int[] { 3, 12 }) ok &= WriteProcessMemory(h, (IntPtr)(at + off), step, (IntPtr)4, out n);
            VirtualProtectEx(h, (IntPtr)at, (IntPtr)Shape.Length, old, out unused);
            if (!ok) return "could not write the step";
            byte[] back = Read(h, (IntPtr)at, Shape.Length);
            if (back == null || !Fits(back, 0, step)) return "the step did not read back";
            place = at; wanted = step; return "";
        } finally { CloseHandle(h); }
    }
    public static bool Still(int pid) {
        IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return false;
        try { byte[] b = Read(h, (IntPtr)place, Shape.Length); return b != null && Fits(b, 0, wanted); } finally { CloseHandle(h); }
    }
}
"@
        $until = (Get-Date).AddSeconds(30)
        $game = $null
        while ((Get-Date) -lt $until) {
            $game = Get-Process -Name 'armoredcore6' -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($game -and ((Get-Date) - $game.StartTime).TotalSeconds -ge 5) { break }
            Start-Sleep -Milliseconds 250
        }
        $antiCheat = (Get-Process -Name 'start_protected_game' -ErrorAction SilentlyContinue) -or
            ((Get-Service -Name 'EasyAntiCheat_EOS' -ErrorAction SilentlyContinue).Status -eq 'Running')
        if (-not $game) { Write-ACLog 'Frame limit NOT set: the game did not start.' }
        elseif ($antiCheat) { Write-ACLog 'Frame limit NOT set: the anti-cheat is running, so the game was left alone.' }
        else {
            $problem = [ACLimit]::Apply($game.Id, $limit)
            if ($problem) { Write-ACLog ('Frame limit NOT set: {0}. The game runs at its own 120 FPS setting.' -f $problem) }
            else {
                Start-Sleep -Seconds 5
                if ([ACLimit]::Still($game.Id)) { Write-ACLog ('Frame limit set: {0} FPS.' -f $limit) }
                else { Write-ACLog 'Frame limit was set, but the game closed or changed it back.' }
            }
        }
    }

    # Button prompts that follow the device used last (pad or keyboard). Checks for the anti-cheat and the game version itself.
    $prompts = Join-Path $gameDir 'AC6-Prompts.exe'
    if (Test-Path -LiteralPath $prompts) {
        $until = (Get-Date).AddSeconds(30)
        while (-not ($game = Get-Process -Name 'armoredcore6' -ErrorAction SilentlyContinue | Select-Object -First 1) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 250 }
        if ($game) {
            try { Start-Process -FilePath $prompts -ArgumentList $game.Id -WorkingDirectory $gameDir; Write-ACLog 'Automatic button prompts started (see AC6-Prompts.log).' }
            catch { Write-ACLog ('Automatic button prompts did NOT start: {0}' -f $_.Exception.Message) }
        }
    }

    # Verify only; never touch the window.
    $deadline = (Get-Date).AddSeconds(120)
    $seen = $false
    $size = ''
    $matched = $false
    $goneSince = $null
    while ((Get-Date) -lt $deadline) {
        $proc = Get-Process -Name 'armoredcore6' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($proc) {
            $seen = $true
            if ($proc.MainWindowHandle -ne [IntPtr]::Zero) {
                $r = New-Object ACDisplayMode+RECT
                if ([ACDisplayMode]::GetWindowRect($proc.MainWindowHandle, [ref]$r)) {
                    $size = '{0}x{1} at ({2},{3})' -f ($r.Right - $r.Left), ($r.Bottom - $r.Top), $r.Left, $r.Top
                    if (($r.Right - $r.Left) -eq $w -and ($r.Bottom - $r.Top) -eq $h) { $matched = $true; break }
                }
            }
            $goneSince = $null
        } elseif ($seen) {
            # Launchers can restart the game once; only a lasting absence is a failure.
            if (-not $goneSince) { $goneSince = Get-Date }
            elseif (((Get-Date) - $goneSince).TotalSeconds -gt 20) { throw 'The game started and then closed before its window filled the screen.' }
        }
        Start-Sleep -Milliseconds 500
    }
    if ($matched) { Write-ACLog ('Borderless verified: game window {0}' -f $size) }
    elseif ($size) { Write-ACLog ('Game window is {0}; expected {1}x{2}. Check the in-game screen mode.' -f $size, $w, $h) }
    elseif ($seen) { Write-ACLog 'The game is running, but its window was not visible within 120 s.' }
    else { throw 'The game did not start within 120 s. Make sure Steam is open and signed in.' }
} catch {
    Write-ACLog ('Launch FAILED | Mode: {0} | Error: {1}' -f $Mode, $_.Exception.Message)
    exit 1
}
