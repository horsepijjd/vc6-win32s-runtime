<#
Locates the tools the build scripts need. Dot-source it:  . tools\build-tools.ps1
Defaults match virtuanes-k\win32s and kailleraclient-w32s:
  Visual C++ 6.0   C:\MSVC600\VC98\Bin\VCVARS32.BAT   (cl, link, rc, lib, dumpbin)
  ml.exe           Visual Studio 2019 Professional x86 host tool (any ml.exe that makes 32-bit COFF works)
Override with -VC6 / -Assembler on build.ps1.
#>
$script:DefaultVC6 = if (Test-Path 'C:\MSVC600\VC98\Bin\VCVARS32.BAT') { 'C:\MSVC600\VC98\Bin\VCVARS32.BAT' } else { "$PSScriptRoot\..\VC98\Bin\VCVARS32.BAT" }
$script:DefaultMl = 'C:\Program Files (x86)\Microsoft Visual Studio\2019\Professional\VC\Tools\MSVC\14.29.30133\bin\Hostx86\x86\ml.exe'

function Find-VC6([string]$Vcvars = $script:DefaultVC6) {
    if (!(Test-Path -LiteralPath $Vcvars)) { throw "Visual C++ 6.0 not found: $Vcvars (pass -VC6 <path to VCVARS32.BAT>)" }
    (Resolve-Path -LiteralPath $Vcvars).Path
}

function Find-Dumpbin([string]$Vcvars = $script:DefaultVC6) {
    $dumpbin = Join-Path (Split-Path -Parent $Vcvars) 'DUMPBIN.EXE'
    if (!(Test-Path -LiteralPath $dumpbin)) { throw "DUMPBIN.EXE not found next to $Vcvars" }
    $dumpbin
}

function Find-Ml([string]$Assembler = $script:DefaultMl) {
    if (Test-Path -LiteralPath $Assembler) { return $Assembler }
    $found = Get-ChildItem -Path "${env:ProgramFiles(x86)}\Microsoft Visual Studio" -Recurse -Filter ml.exe -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match 'Hostx86\\x86' } | Select-Object -First 1
    if (!$found) { throw 'ml.exe (x86) not found: pass -Assembler <path>' }
    $found.FullName
}
