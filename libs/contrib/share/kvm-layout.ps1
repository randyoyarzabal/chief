<#
.SYNOPSIS
    Connect or disconnect one Windows display by monitor name.

.DESCRIPTION
    Uses the Windows CCD APIs. No extra module and no admin rights.
    Identify the monitor by its friendly name, such as S2725QC.
    Windows Settings numbers can change after a display is disconnected.

.EXAMPLE
    .\kvm-layout.ps1 -List
    .\kvm-layout.ps1 -Disable S2725QC
    .\kvm-layout.ps1 -Enable S2725QC
#>
param(
  [switch]$List,
  [string]$Disable,
  [string]$Enable
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class KvmCcd {
  public const uint QDC_ALL_PATHS = 1;
  public const uint QDC_ONLY_ACTIVE_PATHS = 2;
  public const uint DISPLAYCONFIG_PATH_ACTIVE = 1;
  public const uint DISPLAYCONFIG_PATH_MODE_IDX_INVALID = 0xffffffff;
  public const uint SDC_APPLY = 0x00000080;
  public const uint SDC_VALIDATE = 0x00000040;
  public const uint SDC_TOPOLOGY_SUPPLIED = 0x00000010;
  public const uint SDC_ALLOW_PATH_ORDER_CHANGES = 0x00002000;
  public const uint SDC_TOPOLOGY_EXTEND = 0x00000004;
  public const uint SDC_ALLOW_CHANGES = 0x00000400;
  public const int ERROR_SUCCESS = 0;
  public const int ERROR_INSUFFICIENT_BUFFER = 122;
  public const int DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME = 1;
  public const int DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME = 2;

  [StructLayout(LayoutKind.Sequential)]
  public struct LUID {
    public uint LowPart;
    public int HighPart;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_RATIONAL {
    public uint Numerator;
    public uint Denominator;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_PATH_SOURCE_INFO {
    public LUID adapterId;
    public uint id;
    public uint modeInfoIdx;
    public uint statusFlags;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_PATH_TARGET_INFO {
    public LUID adapterId;
    public uint id;
    public uint modeInfoIdx;
    public int outputTechnology;
    public int rotation;
    public int scaling;
    public DISPLAYCONFIG_RATIONAL refreshRate;
    public int scanLineOrdering;
    public int targetAvailable;
    public uint statusFlags;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_PATH_INFO {
    public DISPLAYCONFIG_PATH_SOURCE_INFO sourceInfo;
    public DISPLAYCONFIG_PATH_TARGET_INFO targetInfo;
    public uint flags;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct POINTL {
    public int x;
    public int y;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_2DREGION {
    public uint cx;
    public uint cy;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_VIDEO_SIGNAL_INFO {
    public ulong pixelRate;
    public DISPLAYCONFIG_RATIONAL hSyncFreq;
    public DISPLAYCONFIG_RATIONAL vSyncFreq;
    public DISPLAYCONFIG_2DREGION activeSize;
    public DISPLAYCONFIG_2DREGION totalSize;
    public uint videoStandard;
    public int scanLineOrdering;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_TARGET_MODE {
    public DISPLAYCONFIG_VIDEO_SIGNAL_INFO targetVideoSignalInfo;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_SOURCE_MODE {
    public uint width;
    public uint height;
    public int pixelFormat;
    public POINTL position;
  }

  [StructLayout(LayoutKind.Explicit)]
  public struct DISPLAYCONFIG_MODE_INFO_UNION {
    [FieldOffset(0)] public DISPLAYCONFIG_TARGET_MODE targetMode;
    [FieldOffset(0)] public DISPLAYCONFIG_SOURCE_MODE sourceMode;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_MODE_INFO {
    public int infoType;
    public uint id;
    public LUID adapterId;
    public DISPLAYCONFIG_MODE_INFO_UNION modeInfo;
  }

  [StructLayout(LayoutKind.Sequential)]
  public struct DISPLAYCONFIG_DEVICE_INFO_HEADER {
    public int type;
    public int size;
    public LUID adapterId;
    public uint id;
  }

  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DISPLAYCONFIG_SOURCE_DEVICE_NAME {
    public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
    public string viewGdiDeviceName;
  }

  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DISPLAYCONFIG_TARGET_DEVICE_NAME {
    public DISPLAYCONFIG_DEVICE_INFO_HEADER header;
    public uint flags;
    public int outputTechnology;
    public ushort edidManufactureId;
    public ushort edidProductCodeId;
    public uint connectorInstance;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
    public string monitorFriendlyDeviceName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
    public string monitorDevicePath;
  }

  [DllImport("user32.dll")]
  public static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPathArrayElements, out uint numModeInfoArrayElements);

  [DllImport("user32.dll")]
  public static extern int QueryDisplayConfig(uint flags, ref uint numPathArrayElements, [Out] DISPLAYCONFIG_PATH_INFO[] pathArray, ref uint numModeInfoArrayElements, [Out] DISPLAYCONFIG_MODE_INFO[] modeInfoArray, IntPtr currentTopologyId);

  [DllImport("user32.dll")]
  public static extern int SetDisplayConfig(uint numPathArrayElements, [In] DISPLAYCONFIG_PATH_INFO[] pathArray, uint numModeInfoArrayElements, [In] DISPLAYCONFIG_MODE_INFO[] modeInfoArray, uint flags);

  public static int Apply(DISPLAYCONFIG_PATH_INFO[] paths, uint flags) {
    if (paths == null) return 87;
    for (int i = 0; i < paths.Length; i++) {
      paths[i].sourceInfo.modeInfoIdx = DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
      paths[i].targetInfo.modeInfoIdx = DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
    }
    return SetDisplayConfig((uint)paths.Length, paths, 0, null, flags);
  }

  static string Norm(string s) {
    if (string.IsNullOrEmpty(s)) return "";
    var chars = new System.Text.StringBuilder();
    foreach (char c in s.ToUpperInvariant()) {
      if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) chars.Append(c);
    }
    return chars.ToString();
  }

  static bool NameMatch(string friendly, string want) {
    string a = Norm(friendly);
    string b = Norm(want);
    if (a.Length == 0 || b.Length == 0) return false;
    return a == b || a.EndsWith(b) || a.Contains(b);
  }

  static DISPLAYCONFIG_PATH_INFO[] UniqueAvailable() {
    DISPLAYCONFIG_PATH_INFO[] paths;
    DISPLAYCONFIG_MODE_INFO[] modes;
    Query(QDC_ALL_PATHS, out paths, out modes);
    var kept = new System.Collections.Generic.List<DISPLAYCONFIG_PATH_INFO>();
    var seen = new System.Collections.Generic.HashSet<string>();
    foreach (var path in paths) {
      if (path.targetInfo.targetAvailable == 0) continue;
      if ((path.flags & DISPLAYCONFIG_PATH_ACTIVE) == 0) continue;
      string name = TargetName(path);
      if (seen.Add(name)) kept.Add(path);
    }
    foreach (var path in paths) {
      if (path.targetInfo.targetAvailable == 0) continue;
      if ((path.flags & DISPLAYCONFIG_PATH_ACTIVE) != 0) continue;
      string name = TargetName(path);
      if (seen.Add(name)) kept.Add(path);
    }
    return kept.ToArray();
  }

  public static string SetMonitor(string want, bool enable) {
    var paths = UniqueAvailable();
    if (paths.Length == 0) return "Windows reported no connected displays.";
    int matches = 0;
    int active = 0;
    for (int i = 0; i < paths.Length; i++) {
      if (NameMatch(TargetName(paths[i]), want)) {
        matches++;
        if (enable) paths[i].flags |= DISPLAYCONFIG_PATH_ACTIVE;
        else paths[i].flags &= ~DISPLAYCONFIG_PATH_ACTIVE;
      }
      if ((paths[i].flags & DISPLAYCONFIG_PATH_ACTIVE) != 0) active++;
    }
    if (matches == 0) return "No connected display matches '" + want + "'.";
    if (matches > 1) return "More than one display matches '" + want + "'.";
    if (active == 0) return "That would disconnect every display.";
    uint validate = SDC_VALIDATE | SDC_TOPOLOGY_SUPPLIED | SDC_ALLOW_PATH_ORDER_CHANGES;
    int hr = Apply(paths, validate);
    if (hr != ERROR_SUCCESS) return "Windows refused that display layout (validate " + hr + ").";
    uint apply = SDC_APPLY | SDC_TOPOLOGY_SUPPLIED | SDC_ALLOW_PATH_ORDER_CHANGES;
    hr = Apply(paths, apply);
    if (hr != ERROR_SUCCESS) return "Windows did not apply that display layout (apply " + hr + ").";
    return "";
  }

  [DllImport("user32.dll")]
  public static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_SOURCE_DEVICE_NAME requestPacket);

  [DllImport("user32.dll")]
  public static extern int DisplayConfigGetDeviceInfo(ref DISPLAYCONFIG_TARGET_DEVICE_NAME requestPacket);

  public static void Query(uint flags, out DISPLAYCONFIG_PATH_INFO[] paths, out DISPLAYCONFIG_MODE_INFO[] modes) {
    while (true) {
      uint pathCount, modeCount;
      int hr = GetDisplayConfigBufferSizes(flags, out pathCount, out modeCount);
      if (hr != ERROR_SUCCESS) throw new InvalidOperationException("GetDisplayConfigBufferSizes failed: " + hr);
      paths = new DISPLAYCONFIG_PATH_INFO[pathCount];
      modes = new DISPLAYCONFIG_MODE_INFO[modeCount];
      hr = QueryDisplayConfig(flags, ref pathCount, paths, ref modeCount, modes, IntPtr.Zero);
      if (hr == ERROR_INSUFFICIENT_BUFFER) continue;
      if (hr != ERROR_SUCCESS) throw new InvalidOperationException("QueryDisplayConfig failed: " + hr);
      Array.Resize(ref paths, (int)pathCount);
      Array.Resize(ref modes, (int)modeCount);
      return;
    }
  }

  public static string TargetName(DISPLAYCONFIG_PATH_INFO path) {
    var req = new DISPLAYCONFIG_TARGET_DEVICE_NAME();
    req.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
    req.header.size = Marshal.SizeOf(typeof(DISPLAYCONFIG_TARGET_DEVICE_NAME));
    req.header.adapterId = path.targetInfo.adapterId;
    req.header.id = path.targetInfo.id;
    int hr = DisplayConfigGetDeviceInfo(ref req);
    if (hr != ERROR_SUCCESS) return "";
    return req.monitorFriendlyDeviceName ?? "";
  }

  public static string SourceName(DISPLAYCONFIG_PATH_INFO path) {
    var req = new DISPLAYCONFIG_SOURCE_DEVICE_NAME();
    req.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    req.header.size = Marshal.SizeOf(typeof(DISPLAYCONFIG_SOURCE_DEVICE_NAME));
    req.header.adapterId = path.sourceInfo.adapterId;
    req.header.id = path.sourceInfo.id;
    int hr = DisplayConfigGetDeviceInfo(ref req);
    if (hr != ERROR_SUCCESS) return "";
    return req.viewGdiDeviceName ?? "";
  }
}
'@

function Test-NameMatch([string]$Friendly, [string]$Want) {
  if ([string]::IsNullOrWhiteSpace($Want)) { return $false }
  $a = ($Friendly -replace '[^A-Za-z0-9]', '').ToUpperInvariant()
  $b = ($Want -replace '[^A-Za-z0-9]', '').ToUpperInvariant()
  return ($a -eq $b -or $a.EndsWith($b) -or $a.Contains($b))
}

function Get-AvailablePaths {
  $paths = $null
  $modes = $null
  [KvmCcd]::Query([KvmCcd]::QDC_ALL_PATHS, [ref]$paths, [ref]$modes)
  $available = @()
  foreach ($path in $paths) {
    if ($path.targetInfo.targetAvailable -eq 0) { continue }
    $available += $path
  }
  return $available
}

function Select-UniquePaths($paths) {
  $enabledTargets = @{}
  $kept = New-Object System.Collections.Generic.List[object]
  $sorted = $paths | Sort-Object @{ Expression = { if (($_.flags -band [KvmCcd]::DISPLAYCONFIG_PATH_ACTIVE) -ne 0) { 0 } else { 1 } } }, @{ Expression = { $_.sourceInfo.id } }
  foreach ($path in $sorted) {
    $name = [KvmCcd]::TargetName($path)
    $active = (($path.flags -band [KvmCcd]::DISPLAYCONFIG_PATH_ACTIVE) -ne 0)
    if ($active) {
      $enabledTargets[$name] = $true
      $kept.Add($path)
      continue
    }
    if ($enabledTargets.ContainsKey($name)) { continue }
    $kept.Add($path)
    $enabledTargets[$name] = $true
  }
  return $kept
}

function Show-Active {
  $paths = $null
  $modes = $null
  [KvmCcd]::Query([KvmCcd]::QDC_ONLY_ACTIVE_PATHS, [ref]$paths, [ref]$modes)
  foreach ($path in $paths) {
    $name = [KvmCcd]::TargetName($path)
    $src = [KvmCcd]::SourceName($path)
    Write-Output ("active`t" + $name + "`t" + $src)
  }
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.Screen]::AllScreens | ForEach-Object {
    Write-Output ("screen`t" + $_.DeviceName + "`tPrimary=" + $_.Primary + "`t" + $_.Bounds.Width + "x" + $_.Bounds.Height + "`t" + $_.Bounds.X + "," + $_.Bounds.Y)
  }
}

function Apply-Paths($paths) {
  $arr = [KvmCcd+DISPLAYCONFIG_PATH_INFO[]]::new($paths.Count)
  for ($i = 0; $i -lt $paths.Count; $i++) {
    $arr[$i] = $paths[$i]
  }
  $flagsValidate = [KvmCcd]::SDC_VALIDATE -bor [KvmCcd]::SDC_TOPOLOGY_SUPPLIED -bor [KvmCcd]::SDC_ALLOW_PATH_ORDER_CHANGES -bor [KvmCcd]::SDC_ALLOW_CHANGES
  $hr = [KvmCcd]::Apply($arr, $flagsValidate)
  if ($hr -ne 0) { throw "Windows refused that display layout (validate $hr)." }
  $flagsApply = [KvmCcd]::SDC_APPLY -bor [KvmCcd]::SDC_TOPOLOGY_SUPPLIED -bor [KvmCcd]::SDC_ALLOW_PATH_ORDER_CHANGES -bor [KvmCcd]::SDC_ALLOW_CHANGES
  $hr = [KvmCcd]::Apply($arr, $flagsApply)
  if ($hr -ne 0) { throw "Windows did not apply that display layout (apply $hr)." }
}

if ($List) {
  Show-Active
  exit 0
}

if ([string]::IsNullOrWhiteSpace($Disable) -and [string]::IsNullOrWhiteSpace($Enable)) {
  throw "Pass -List, -Disable NAME, or -Enable NAME."
}

$err = if ($Disable) { [KvmCcd]::SetMonitor($Disable, $false) } else { [KvmCcd]::SetMonitor($Enable, $true) }
if ($err) { throw $err }
Start-Sleep -Seconds 2
Show-Active
