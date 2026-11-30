#!/usr/bin/env pwsh
# Symbolizes the frames of a vnv crashes.log against the build's PDB with
# dbghelp (SymFromAddr). No debugger needed. ASCII only.
#   -Exe <victory.exe> -Pdb <victory.pdb> -Crashes <crashes.log>
param(
  [string]$Exe = 'D:\ABDM\GTA6\GTAVI-Repos\MY OWN PROJECT\state\builds\vnv-41adb551-release.exe',
  [string]$Pdb = 'D:\g6t\vnv\release\victory.pdb',
  [string]$Crashes = 'D:\ABDM\GTA6\Work\runs\20261130-065433-vn\crashes.log'
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class DbgHelp {
  [StructLayout(LayoutKind.Sequential)] public struct SYMBOL_INFO {
    public uint SizeOfStruct, TypeIndex, Reserved, Index, Size;
    public ulong ModBase, Flags, Value, Address;
    public uint Register, Scope, Tag, NameLen, MaxNameLen;
    [MarshalAs(UnmanagedType.ByValArray, SizeConst = 1024)] public byte[] Name;
  }
  [DllImport("dbghelp.dll", SetLastError = true)] public static extern uint SymSetOptions(uint o);
  [DllImport("dbghelp.dll", SetLastError = true)] public static extern bool SymInitializeW(IntPtr h, string path, bool invade);
  [DllImport("dbghelp.dll", SetLastError = true)] public static extern ulong SymLoadModuleExW(IntPtr h, IntPtr file, string image, string module, ulong base_, uint size, IntPtr data, uint flags);
  [DllImport("dbghelp.dll", SetLastError = true)] public static extern bool SymFromAddrW(IntPtr h, ulong addr, out ulong disp, ref SYMBOL_INFO sym);
  [DllImport("dbghelp.dll", SetLastError = true)] public static extern bool SymGetLineFromAddrW64(IntPtr h, ulong addr, out uint disp, ref IMAGEHLP_LINEW64 line);
  [StructLayout(LayoutKind.Sequential)] public struct IMAGEHLP_LINEW64 { public uint SizeOfStruct; public IntPtr Key; public uint LineNumber; public IntPtr FileName; public ulong Address; }
  [DllImport("kernel32.dll")] public static extern IntPtr GetCurrentProcess();
  public static string Sym(IntPtr h, ulong addr, out ulong disp, out string line) {
    disp = 0; line = "";
    SYMBOL_INFO s = new SYMBOL_INFO(); s.SizeOfStruct = (uint)Marshal.SizeOf(typeof(SYMBOL_INFO)); s.MaxNameLen = 1024;
    string name = "?";
    if (SymFromAddrW(h, addr, out disp, ref s)) { name = Encoding.Unicode.GetString(s.Name, 0, (int)s.NameLen * 2); }
    IMAGEHLP_LINEW64 l = new IMAGEHLP_LINEW64(); l.SizeOfStruct = (uint)Marshal.SizeOf(typeof(IMAGEHLP_LINEW64)); uint ld;
    if (SymGetLineFromAddrW64(h, addr, out ld, ref l)) { line = Marshal.PtrToStringUni(l.FileName) + ":" + l.LineNumber; }
    return name;
  }
}
'@
$h = [DbgHelp]::GetCurrentProcess()
[void][DbgHelp]::SymSetOptions(0x4 -bor 0x2 -bor 0x1)   # UNDNAME | DEFERRED_LOADS | CASE_INSENSITIVE
$dir = Split-Path $Exe -Parent
if (-not [DbgHelp]::SymInitializeW($h, "$dir;$(Split-Path $Pdb -Parent)", $false)) { throw "SymInitialize failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
$base = [DbgHelp]::SymLoadModuleExW($h, [IntPtr]::Zero, $Exe, 'victory', 0x10000000, 0, [IntPtr]::Zero, 0)
if ($base -eq 0) { throw "SymLoadModule failed $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
"module base (fake) {0:x}" -f $base
# prove the PDB is bound: a known-export probe is not available, so report via the first frame
foreach ($line in Get-Content -LiteralPath $Crashes) {
  if ($line -match 'victory-image-\S+\.dll\+0x([0-9a-f]+)') {
    $off = [Convert]::ToUInt64($Matches[1], 16)
    $disp = [uint64]0; $src = ''
    $name = [DbgHelp]::Sym($h, $base + $off, [ref]$disp, [ref]$src)
    $tag = ($line.Trim() -split '\s+')[0]
    '{0,-6} +{1:x9}  {2,-72} +0x{3:x}  {4}' -f $tag, $off, $name, $disp, $src
  }
}
