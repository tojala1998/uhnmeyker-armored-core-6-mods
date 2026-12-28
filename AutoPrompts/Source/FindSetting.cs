// FindSetting.exe <process name> <folder>: finds the byte behind a setting that is switched by hand. Only READS the game's memory.
// Commands are written to <folder>\cmd.txt: "A" = the setting is on its first choice, "B" = on its second, "quit". Answers go to <folder>\out.txt.
using System; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Runtime.InteropServices; using System.Threading; using System.Threading.Tasks;
static unsafe class W {
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, int p);
  [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte* b, IntPtr n, out IntPtr d);
  [StructLayout(LayoutKind.Sequential)] struct MBI { public IntPtr Base, AllocBase; public uint AllocProt, pad; public IntPtr Size; public uint State, Prot, Type, pad2; }
  [DllImport("kernel32.dll")] static extern IntPtr VirtualQueryEx(IntPtr h, IntPtr a, out MBI m, IntPtr s);
  class Block { public long At; public int Size; public byte[] Data; }
  static IntPtr h; static List<Block> snap; static List<long> at = new List<long>(); static List<byte> va = new List<byte>(), vb = new List<byte>(); static bool have; static string dir;
  const int Max = 1 << 24;
  static void Say(string s) { File.AppendAllText(Path.Combine(dir, "out.txt"), DateTime.Now.ToString("HH:mm:ss ") + s + "\r\n"); }
  static byte[] Read(long a, int n) { byte[] b = new byte[n]; IntPtr d; fixed (byte* p = b) return ReadProcessMemory(h, (IntPtr)a, p, (IntPtr)n, out d) && (long)d == n ? b : null; }
  // Each byte is kept as 2 bits: 0, 1, 2, or 3 = anything else / changes by itself. So 12 GB fits in 3 GB.
  static readonly ParallelOptions Four = new ParallelOptions { MaxDegreeOfParallelism = 4 };
  [ThreadStatic] static byte[] buf;
  static List<Block> List() {
    List<Block> l = new List<Block>(); long a = 0, total = 0; MBI m;
    while (VirtualQueryEx(h, (IntPtr)a, out m, (IntPtr)sizeof(MBI)) != IntPtr.Zero) {
      long s = (long)m.Base, z = (long)m.Size;
      if (m.State == 0x1000 && (m.Prot == 4 || m.Prot == 8 || m.Prot == 0x40) && m.Type != 0x40000)   // committed, read-write, not shared
        for (long o = 0; o < z; o += Max) { int n = (int)Math.Min(Max, z - o); l.Add(new Block { At = s + o, Size = n }); total += n; }
      a = s + z; if (a <= 0 || a >= 0x7fffffff0000) break; }
    Say("memory to look at: " + (total >> 20) + " MB"); return l;
  }
  static bool Load(Block k) { if (buf == null) buf = new byte[Max]; IntPtr d; fixed (byte* p = buf) return ReadProcessMemory(h, (IntPtr)k.At, p, (IntPtr)k.Size, out d) && (long)d == k.Size; }
  // after the first "A": every later look keeps only what fits
  static void Look(bool b) {
    if (snap == null && !have) { snap = List(); Parallel.ForEach(snap, Four, k => { if (!Load(k)) return; byte[] q = new byte[(k.Size + 3) / 4]; bool any = false;
        fixed (byte* p = buf) for (int i = 0; i < k.Size; i++) { int v = p[i] < 3 ? p[i] : 3; if (v != 3) any = true; q[i >> 2] |= (byte)(v << ((i & 3) * 2)); } if (any) k.Data = q; }); return; }
    if (!have) {
      if (!b) { long dropped = 0; Parallel.ForEach(snap, Four, k => { if (k.Data == null) return; if (!Load(k)) { k.Data = null; return; } long c = 0;
          fixed (byte* p = buf) for (int i = 0; i < k.Size; i++) { int sh = (i & 3) * 2, v = k.Data[i >> 2] >> sh & 3; if (v != 3 && p[i] != v) { k.Data[i >> 2] |= (byte)(3 << sh); c++; } } Interlocked.Add(ref dropped, c); });
        Say("still A: left out " + dropped + " bytes that change by themselves"); return; }
      Parallel.ForEach(snap, Four, k => { if (k.Data == null || !Load(k)) return; List<long> x = new List<long>(); List<byte> y = new List<byte>(), z = new List<byte>();
        fixed (byte* p = buf) for (int i = 0; i < k.Size; i++) { int v = k.Data[i >> 2] >> ((i & 3) * 2) & 3; if (v != 3 && p[i] < 3 && p[i] != v) { x.Add(k.At + i); y.Add((byte)v); z.Add(p[i]); } } lock (at) { at.AddRange(x); va.AddRange(y); vb.AddRange(z); } });
      snap = null; have = true; GC.Collect(); }
    else { int w = 0; for (int i = 0; i < at.Count; i++) { byte[] n = Read(at[i], 1); if (n != null && n[0] == (b ? vb[i] : va[i])) { at[w] = at[i]; va[w] = va[i]; vb[w] = vb[i]; w++; } } at.RemoveRange(w, at.Count - w); va.RemoveRange(w, va.Count - w); vb.RemoveRange(w, vb.Count - w); }
    Say("possible places: " + at.Count); if (at.Count <= 60) for (int i = 0; i < at.Count; i++) Say("  " + at[i].ToString("x") + "  A=" + va[i] + " B=" + vb[i]);
  }
  static int Main(string[] a) {
    dir = a[1]; Process[] p = Process.GetProcessesByName(a[0]); if (p.Length != 1) { Say("found " + p.Length + " copies of " + a[0]); return 1; }
    h = OpenProcess(0x0410, false, p[0].Id); if (h == IntPtr.Zero) { Say("could not open it"); return 1; }
    Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.BelowNormal; string c = Path.Combine(dir, "cmd.txt"); Say("ready, " + a[0] + " " + p[0].Id + " base " + p[0].MainModule.BaseAddress.ToString("x"));
    DateTime end = DateTime.Now.AddMinutes(60);
    while (!p[0].HasExited && DateTime.Now < end) { if (File.Exists(c)) { string s = null; try { s = File.ReadAllText(c).Trim(); File.Delete(c); } catch { }
        if (s == "quit") break; if (s == "A" || s == "B") { Stopwatch t = Stopwatch.StartNew(); Look(s == "B"); Say(s + " done in " + t.ElapsedMilliseconds + " ms"); } } Thread.Sleep(100); }
    Say("ended"); return 0; }
}
