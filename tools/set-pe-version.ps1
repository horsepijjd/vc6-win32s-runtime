<#
Prepares a PE image linked by Visual C++ 6.0 for Win32s 1.25a and Windows NT 3.1:
 * operating system and subsystem version 3.10 (the VC6 linker refuses /SUBSYSTEM:WINDOWS,3.10;
   NT 3.1 does not run images that ask for 4.0);
 * uninitialized data (the .bss tail of .data, VirtualSize > SizeOfRawData) is stored as zeros in
   the file: Win32s under WinOS/2 does not zero it, so static variables started with garbage;
 * the stack commit equals the stack reserve (1 MB by default): Win32s under WinOS/2 does not grow
   the stack past the committed size, so __chkstk probes of large stack frames crashed;
 * the sections holding the import directory and the import address table become writable.
   VC6 puts them in the read-only .rdata section; Win32s 1.25a fills the import address table in
   place and rejects such images ("Unexpected DOS error: 21" from Program Manager, i.e. WinExec
   error 21). The NT 3.1 SDK linker put them in a writable .idata section.
The checksum stays 0 as the linker leaves it.
#>
param([Parameter(Mandatory = $true)][string[]]$Path, [int]$Major = 3, [int]$Minor = 10, [switch]$PadBss, [int]$StackCommit = -1)
$ErrorActionPreference = 'Stop'
# Rewrites the image so that every section whose VirtualSize exceeds its raw size (and has raw data)
# carries explicit zeros up to its VirtualSize, rounded to the file alignment. Later sections and
# any data after the last section (e.g. a COFF symbol table) move accordingly.
function StoreUninitialized([byte[]]$bytes, [int]$pe, [int]$opt, [int]$sections, [int]$optSize) {
    $align = [BitConverter]::ToInt32($bytes, $opt + 36)
    $headersEnd = [BitConverter]::ToInt32($bytes, $opt + 60)
    $list = @()
    $end = $headersEnd
    for ($s = 0; $s -lt $sections; $s++) {
        $h = $opt + $optSize + $s * 40
        $item = [pscustomobject]@{ H = $h; VS = [BitConverter]::ToInt32($bytes, $h + 8); Raw = [BitConverter]::ToInt32($bytes, $h + 16); Ptr = [BitConverter]::ToInt32($bytes, $h + 20) }
        if ($item.Raw -and $item.Ptr + $item.Raw -gt $end) { $end = $item.Ptr + $item.Raw }
        $list += $item
    }
    if (!($list | Where-Object { $_.Raw -gt 0 -and $_.VS -gt $_.Raw })) { return ,$bytes }
    $ordered = $list | Where-Object { $_.Raw -gt 0 } | Sort-Object Ptr
    $out = New-Object IO.MemoryStream
    $out.Write($bytes, 0, $ordered[0].Ptr)
    foreach ($item in $ordered) {
        $newRaw = $item.Raw
        if ($item.VS -gt $item.Raw) { $newRaw = [int]([Math]::Ceiling($item.VS / $align) * $align) }
        $item | Add-Member NewPtr ([int]$out.Length)
        $item | Add-Member NewRaw $newRaw
        $out.Write($bytes, $item.Ptr, $item.Raw)
        if ($newRaw -gt $item.Raw) { $zeros = New-Object byte[] ($newRaw - $item.Raw); $out.Write($zeros, 0, $zeros.Length) }
    }
    $shift = [int]$out.Length - $end
    if ($bytes.Length -gt $end) { $out.Write($bytes, $end, $bytes.Length - $end) }
    $result = $out.ToArray()
    foreach ($item in $ordered) {
        [BitConverter]::GetBytes($item.NewRaw).CopyTo($result, $item.H + 16)
        [BitConverter]::GetBytes($item.NewPtr).CopyTo($result, $item.H + 20)
    }
    $symbols = [BitConverter]::ToInt32($result, $pe + 12)   # PointerToSymbolTable
    if ($symbols -ge $end) { [BitConverter]::GetBytes($symbols + $shift).CopyTo($result, $pe + 12) }
    return ,$result
}
foreach ($file in $Path) {
    $full = (Resolve-Path -LiteralPath $file).Path
    $bytes = [IO.File]::ReadAllBytes($full)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    if ([BitConverter]::ToUInt32($bytes, $pe) -ne 0x4550) { throw "$file is not a PE image" }
    $opt = $pe + 24
    if ([BitConverter]::ToUInt16($bytes, $opt) -ne 0x10B) { throw "$file is not PE32" }
    foreach ($offset in 40, 48) {   # MajorOperatingSystemVersion, MajorSubsystemVersion
        $bytes[$opt + $offset] = [byte]$Major; $bytes[$opt + $offset + 1] = 0
        $bytes[$opt + $offset + 2] = [byte]$Minor; $bytes[$opt + $offset + 3] = 0
    }
    $sections = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $optSize = [BitConverter]::ToUInt16($bytes, $pe + 20)
    $rvas = @([BitConverter]::ToUInt32($bytes, $opt + 96 + 8), [BitConverter]::ToUInt32($bytes, $opt + 96 + 12 * 8)) | Where-Object { $_ }
    for ($s = 0; $s -lt $sections; $s++) {
        $h = $opt + $optSize + $s * 40
        $va = [BitConverter]::ToUInt32($bytes, $h + 12)
        $size = [Math]::Max([BitConverter]::ToUInt32($bytes, $h + 8), [BitConverter]::ToUInt32($bytes, $h + 16))
        foreach ($rva in $rvas) {
            if ($rva -ge $va -and $rva -lt $va + $size) { $bytes[$h + 39] = $bytes[$h + 39] -bor 0x80 }   # IMAGE_SCN_MEM_WRITE
        }
    }
    # SizeOfStackCommit: -1 = the whole reserve, 0 = as linked, otherwise this many bytes (page aligned).
    $reserve = [BitConverter]::ToUInt32($bytes, $opt + 72)
    if ($StackCommit -ne 0) {
        $commit = if ($StackCommit -lt 0) { $reserve } else { [uint32]([Math]::Min([int64]$reserve, [int64](([Math]::Ceiling($StackCommit / 4096)) * 4096))) }
        [BitConverter]::GetBytes([uint32]$commit).CopyTo($bytes, $opt + 76)
    }
    if ($PadBss) { $bytes = StoreUninitialized $bytes $pe $opt $sections $optSize }
    [IO.File]::WriteAllBytes($full, $bytes)
}
