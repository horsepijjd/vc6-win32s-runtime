<#
Builds example\hello.cpp into out\HELLO.EXE with Visual C++ 6.0 for Win32s 1.25a / Windows NT 3.1:
static single-threaded CRT (/ML), shims for the imports those systems lack, /OPT:NOWIN98 /FIXED:NO
/ENTRY:W32sEntry, then set-pe-version.ps1 and check-imports.ps1.

  powershell -ExecutionPolicy Bypass -File build.ps1 [-Debug] [-Run]
-Run starts out\HELLO.EXE /auto and fails unless it exits with code 0.
#>
param(
    # Visual C++ 6.0: C:\MSVC600 when installed there, otherwise the copy in this repository (VC98, Common).
    [string]$VC6 = $(if (Test-Path 'C:\MSVC600\VC98\Bin\VCVARS32.BAT') { 'C:\MSVC600\VC98\Bin\VCVARS32.BAT' } else { "$PSScriptRoot\VC98\Bin\VCVARS32.BAT" }),
    [string]$Assembler = 'C:\Program Files (x86)\Microsoft Visual Studio\2019\Professional\VC\Tools\MSVC\14.29.30133\bin\Hostx86\x86\ml.exe',
    [string]$OutputDirectory = "$PSScriptRoot\out",
    [switch]$Debug,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\tools\build-tools.ps1"
$VC6 = Find-VC6 $VC6
$Assembler = Find-Ml $Assembler
$root = $PSScriptRoot
$src = Join-Path $root 'src'
$tools = Join-Path $root 'tools'
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$output = (Resolve-Path -LiteralPath $OutputDirectory).Path
$obj = Join-Path $root 'obj'
New-Item -ItemType Directory -Force -Path $obj | Out-Null

# 1. Shims for the imports NT 3.1 / Win32s lack (the list is imports.sample.txt; use your own imports.txt in a real project).
$shims = Join-Path $obj 'shims.obj'
& "$tools\make-shims.ps1" -Spec "$root\imports.sample.txt" -Output $shims -Assembler $Assembler | Out-Null

# 2. Compile and link.
$optimize = if ($Debug) { '/Od /Zi' } else { '/O2' }
$flags = "/nologo /c $optimize /ML /GX /W3 /DWIN32 /D_WINDOWS /DNDEBUG /D_MBCS /I`"$src`""
$exe = Join-Path $output 'HELLO.EXE'
$debugLink = if ($Debug) { '/debug /debugtype:coff' } else { '' }
$cmd = @('@echo off', "call `"$VC6`" >nul", "cd /d `"$root`"",
    "cl $flags /Fo`"$obj\w32srt.obj`" `"$src\w32srt.cpp`"", 'if errorlevel 1 exit /b 1',
    "cl $flags /Fo`"$obj\hello.obj`" `"$root\example\hello.cpp`"", 'if errorlevel 1 exit /b 1',
    "link /nologo /SUBSYSTEM:WINDOWS /FIXED:NO /OPT:NOWIN98 /ENTRY:W32sEntry /MACHINE:I386 $debugLink /MAP:`"$output\HELLO.MAP`" /OUT:`"$exe`" `"$obj\hello.obj`" `"$obj\w32srt.obj`" `"$shims`" kernel32.lib user32.lib gdi32.lib",
    'if errorlevel 1 exit /b 1')
$batch = Join-Path $obj 'build.cmd'
$cmd | Set-Content -Encoding Ascii -LiteralPath $batch
& cmd.exe /d /c "`"$batch`" 2>&1"
if ($LASTEXITCODE -ne 0) { throw "Build failed ($LASTEXITCODE)." }

# 3. PE version 3.10 + writable import section, then verify the imports.
& "$tools\set-pe-version.ps1" -Path $exe
& "$tools\check-imports.ps1" -Path $exe -Dumpbin (Find-Dumpbin $VC6)
Write-Output $exe

if ($Run) {
    $p = Start-Process -FilePath $exe -ArgumentList '/auto' -PassThru
    if (!$p.WaitForExit(30000)) { $p.Kill(); throw 'HELLO.EXE /auto did not exit within 30 s' }
    Write-Host "HELLO.EXE /auto exit code $($p.ExitCode)"
    if (Test-Path "$output\HELLO.TXT") { Get-Content "$output\HELLO.TXT" | Write-Host }
    if ($p.ExitCode -ne 0) { throw "HELLO.EXE /auto failed with exit code $($p.ExitCode)" }
}
