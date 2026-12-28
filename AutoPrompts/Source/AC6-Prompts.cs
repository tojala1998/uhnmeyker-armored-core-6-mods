// AC6-Prompts.exe [process id]  -  shows pad or keyboard prompts in Armored Core VI, depending on what was used last.
// Without a process id it waits up to 5 minutes for the game to start. It ends with the game. It flips the game's own "on-screen prompts" setting in memory (1 = keyboard, 0 = pad).
// It does nothing if the anti-cheat is running or the game is another version than the one it was made for.
// Input is only looked at while the game is in front; nothing about which keys were pressed is kept. Log: AC6-Prompts.log beside this file.
// AC6-Prompts.exe -test runs the checks of the pad reading.
using System; using System.Diagnostics; using System.IO; using System.Runtime.InteropServices; using System.ServiceProcess; using System.Windows.Forms;
class Prompts : NativeWindow {
  const long Pointer = 0x4e03728; const int Offset = 4;               // the game's settings block, and the prompt choice in it
  const uint Stamp = 0x6822405f, ImageSize = 0x6c2fc00;                     // the game version this was made for
  const int HoldMs = 250, MouseCounts = 25;                           // shortest time between two changes; mouse travel that counts as "used"
  [StructLayout(LayoutKind.Sequential)] struct RID { public ushort Page, Usage; public uint Flags; public IntPtr Window; }
  [StructLayout(LayoutKind.Sequential)] struct XState { public uint Packet; public ushort Buttons; public byte L, R; public short LX, LY, RX, RY; }
  [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterRawInputDevices(RID[] r, int n, int size);
  [DllImport("user32.dll")] static extern int GetRawInputData(IntPtr h, uint cmd, byte[] b, ref int size, int head);
  [DllImport("user32.dll")] static extern int GetRawInputDeviceInfoW(IntPtr h, uint cmd, byte[] b, ref int size);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, IntPtr n, out IntPtr d);
  [DllImport("kernel32.dll")] static extern bool WriteProcessMemory(IntPtr h, IntPtr a, byte[] b, IntPtr n, out IntPtr d);
  [DllImport("xinput1_4.dll")] static extern int XInputGetState(int i, out XState s);
  static readonly string LogFile = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "AC6-Prompts.log");
  static void Log(string s) { try { File.AppendAllText(LogFile, DateTime.Now.ToString("[yyyy-MM-dd HH:mm:ss] ") + s + "\r\n"); } catch { } }

  readonly Process game; readonly IntPtr h; readonly long start; readonly byte[] raw = new byte[1024], one = new byte[1], eight = new byte[8];
  readonly Stopwatch clock = Stopwatch.StartNew(); long lastChange = -9999, mouseAt; int mouse, toPad, toKeys, fails; IntPtr padDevice; int padKind; bool seenPad, front;
  readonly bool[] xThere = new bool[4]; int tick;

  // Is a stick, trigger or button of a PlayStation pad in use? r = one report, at = where it starts, size = its length.
  // Bluetooth sends 0x31 (78 bytes), or a short 0x01 until a program asks for more; a cable sends 0x01 (64 bytes).
  internal static bool Used(byte[] r, int at, int size) {
    int s, b, t; if (size >= 12 && r[at] == 0x31) { s = at + 2; b = s + 7; t = s + 4; } else if (size == 64 && r[at] == 1) { s = at + 1; b = s + 7; t = s + 4; } else if (size >= 10 && r[at] == 1) { s = at + 1; b = s + 4; t = s + 7; } else return false;
    for (int i = 0; i < 4; i++) if (Math.Abs(r[s + i] - 128) > 45) return true;
    if (r[t] > 40 || r[t + 1] > 40) return true;
    return (r[b] & 15) < 8 || (r[b] & 0xF0) != 0 || r[b + 1] != 0 || (r[b + 2] & 3) != 0 || (s == at + 1 && size != 64 ? false : (r[b + 2] & 0xF0) != 0);   // d-pad, buttons, PS and touchpad click, the Edge's extra buttons
  }
  static bool XUsed(XState s) { return s.Buttons != 0 || s.L > 40 || s.R > 40 || Math.Abs((int)s.LX) > 11500 || Math.Abs((int)s.LY) > 11500 || Math.Abs((int)s.RX) > 11500 || Math.Abs((int)s.RY) > 11500; }

  Prompts(Process g) {
    game = g; start = (long)g.MainModule.BaseAddress; h = OpenProcess(0x0438, false, g.Id); if (h == IntPtr.Zero) throw new Exception("could not open the game");
    CreateHandle(new CreateParams { Caption = "AC6-Prompts", Parent = (IntPtr)(-3) });
    RID[] r = new RID[4]; ushort[] u = { 2, 6, 5, 4 }; for (int i = 0; i < 4; i++) r[i] = new RID { Page = 1, Usage = u[i], Flags = 0x100, Window = Handle };   // mouse, keyboard, gamepad, joystick; also while another window is in front
    if (!RegisterRawInputDevices(r, 4, Marshal.SizeOf(typeof(RID)))) throw new Exception("could not listen for input, code " + Marshal.GetLastWin32Error());
    Timer t = new Timer { Interval = 50 }; t.Tick += delegate { Tick(); }; t.Start();
  }
  void Tick() {
    if (tick++ % 20 == 0 && game.HasExited) { Log("game closed; changed to pad " + toPad + " times, to keyboard " + toKeys + " times"); Application.ExitThread(); return; }
    int pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); front = pid == game.Id; if (!front) return;
    for (int i = 0; i < 4; i++) if (xThere[i] || tick % 60 == i * 10) { XState s; xThere[i] = XInputGetState(i, out s) == 0; if (xThere[i] && XUsed(s)) Set(0); }   // Xbox pads; empty slots are asked rarely, that is slow
  }
  void Set(byte v) {
    long now = clock.ElapsedMilliseconds; if (!front || now - lastChange < HoldMs) return; IntPtr d;
    if (!ReadProcessMemory(h, (IntPtr)(start + Pointer), eight, (IntPtr)8, out d)) return; long at = BitConverter.ToInt64(eight, 0); if (at < 0x10000) return;   // not there yet while the game is starting
    if (!ReadProcessMemory(h, (IntPtr)(at + Offset), eight, (IntPtr)4, out d)) return; int is_ = BitConverter.ToInt32(eight, 0); if (is_ == v) return;
    if (is_ != 0 && is_ != 1) { if (fails++ == 0) Log("the setting holds " + is_ + ", expected 0 or 1: left alone"); return; }
    one[0] = v; if (WriteProcessMemory(h, (IntPtr)(at + Offset), one, (IntPtr)1, out d)) { lastChange = now; if (v == 0) toPad++; else toKeys++; if (toPad + toKeys <= 6) Log("prompts: " + (v == 0 ? "pad" : "keyboard")); }
  }
  protected override void WndProc(ref Message m) {
    if (m.Msg == 0xFF && front) { int size = raw.Length; int n = GetRawInputData(m.LParam, 0x10000003, raw, ref size, 24);
      if (n > 24) { int type = BitConverter.ToInt32(raw, 0); IntPtr dev = (IntPtr)BitConverter.ToInt64(raw, 8);
        if (type == 1 && dev != IntPtr.Zero) { if ((raw[24 + 2] & 1) == 0 && raw[24 + 6] != 0xFF) Set(1); }                      // a key going down; typed-by-software keys do not count
        else if (type == 0 && dev != IntPtr.Zero) { long now = clock.ElapsedMilliseconds; if (now - mouseAt > 150) { mouse = 0; mouseAt = now; } mouse += Math.Abs(BitConverter.ToInt32(raw, 24 + 12)) + Math.Abs(BitConverter.ToInt32(raw, 24 + 16)); if (BitConverter.ToUInt16(raw, 24 + 4) != 0 || mouse >= MouseCounts) { mouse = 0; Set(1); } }
        else if (type == 2) { int each = BitConverter.ToInt32(raw, 24), count = BitConverter.ToInt32(raw, 28); if (dev != padDevice) { padDevice = dev; padKind = Kind(dev); if (padKind == 1 && !seenPad) { seenPad = true; Log("PlayStation pad found, report " + raw[32].ToString("x2") + ", " + each + " bytes"); } }
          if (padKind == 1) for (int i = 0; i < count && 32 + (i + 1) * each <= n; i++) if (Used(raw, 32 + i * each, each)) { Set(0); break; } } } }
    base.WndProc(ref m);
  }
  static int Kind(IntPtr dev) { byte[] b = new byte[32]; b[0] = 32; int size = 32; if (GetRawInputDeviceInfoW(dev, 0x2000000b, b, ref size) <= 0) return 0; int vid = BitConverter.ToInt32(b, 8), pid = BitConverter.ToInt32(b, 12); return vid == 0x54C && (pid == 0xCE6 || pid == 0xDF2) ? 1 : 0; }   // DualSense, DualSense Edge

  static int Test() {
    int bad = 0; Action<string, bool, bool> c = (n, got, want) => { if (got != want) { bad++; Log("TEST wrong: " + n); } };
    Func<int, byte, int, int, byte[]> mk = (len, id, s, b) => { byte[] r = new byte[len]; r[0] = id; for (int i = 0; i < 4; i++) r[s + i] = 128; r[b] = 8; return r; };
    int[][] k = { new[] { 78, 0x31, 2, 9, 6 }, new[] { 64, 1, 1, 8, 5 }, new[] { 78, 1, 1, 5, 8 } };                        // length, id, sticks, buttons, triggers
    foreach (int[] x in k) { string n = x[0] + "/" + x[1] + " "; byte[] r = mk(x[0], (byte)x[1], x[2], x[3]); c(n + "at rest", Used(r, 0, x[0]), false);
      r[x[2]] = 140; r[x[2] + 3] = 112; c(n + "stick drift", Used(r, 0, x[0]), false); r[x[2] + 1] = 255; c(n + "stick", Used(r, 0, x[0]), true); r = mk(x[0], (byte)x[1], x[2], x[3]); r[x[3]] = 0x28; c(n + "cross", Used(r, 0, x[0]), true);
      r[x[3]] = 0; c(n + "d-pad up", Used(r, 0, x[0]), true); r[x[3]] = 8; r[x[3] + 1] = 2; c(n + "R1", Used(r, 0, x[0]), true); r[x[3] + 1] = 0; r[x[4] + 1] = 200; c(n + "R2", Used(r, 0, x[0]), true);
      r[x[4] + 1] = 0; if (x[0] == 78 && x[1] == 1) r[x[3] + 2] = 0xF4; c(n + "report counter", Used(r, 0, x[0]), false); }
    Log("test: " + (bad == 0 ? "all fine" : bad + " wrong")); return bad; }

  // The game needs a moment after it starts before its module can be read.
  static Process Wait() { for (int i = 0; i < 300; i++) { Process[] p = Process.GetProcessesByName("armoredcore6"); if (p.Length > 0 && (DateTime.Now - p[0].StartTime).TotalSeconds > 5) return p[0]; System.Threading.Thread.Sleep(1000); } return null; }

  [STAThread] static int Main(string[] a) {
    if (a.Length == 1 && a[0] == "-test") return Test();
    try { bool first; using (new System.Threading.Mutex(true, @"Local\AC6-Prompts", out first)) { if (!first) return 0;
        Process g = a.Length > 0 ? Process.GetProcessById(int.Parse(a[0])) : Wait(); if (g == null) throw new Exception("the game was not started"); if (g.ProcessName != "armoredcore6") throw new Exception("that is not Armored Core VI");
        if (Process.GetProcessesByName("start_protected_game").Length > 0) throw new Exception("the anti-cheat is running");
        try { using (ServiceController s = new ServiceController("EasyAntiCheat_EOS")) if (s.Status != ServiceControllerStatus.Stopped) throw new Exception("the anti-cheat is running"); } catch (InvalidOperationException) { }   // not installed
        byte[] pe = new byte[4096]; using (FileStream f = new FileStream(g.MainModule.FileName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) f.Read(pe, 0, 4096); int p = BitConverter.ToInt32(pe, 60);
        if (BitConverter.ToUInt32(pe, p + 8) != Stamp || BitConverter.ToUInt32(pe, p + 80) != ImageSize) throw new Exception("the game was updated, so the setting may have moved");
        Prompts w = new Prompts(g); Log("started for game " + g.Id); Application.Run(); GC.KeepAlive(w); } return 0; }
    catch (Exception e) { Log("not active: " + e.Message); return 1; }
  }
}
