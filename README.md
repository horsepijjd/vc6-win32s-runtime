# vc6-win32s-runtime

Support code and build scripts that make programs built with **Visual C++ 6.0** (static, single-threaded C runtime)
run on **Win32s 1.25a** (Windows 3.1 / Windows for Workgroups 3.11, WinOS/2) and **Windows NT 3.1**, and still run
on every later Windows. It is the "fixed VC6 runtime" that was developed inside VirtuaNES-K's `win32s` branch,
moved into its own repository.

This repository is a fork of [itsmattkc/MSVC600](https://github.com/itsmattkc/MSVC600), the portable Visual C++ 6.0
command line tools (`VC98`, `Common`, including the C runtime source in `VC98\CRT\SRC`). The scripts use
`C:\MSVC600` when Visual C++ 6.0 is installed there and the copy in this repository otherwise, so a clone is enough
to build. The runtime's own files are `src`, `tools`, `example`, `build.ps1` and `imports.sample.txt`.

Consumers: [VirtuaNES-K](https://github.com/horsepijjd/virtuanes-k) (branch `win32s`, `win32s\fallbacks.cpp`),
[kailleraclient-w32s](https://github.com/horsepijjd/kailleraclient-w32s) (`tools\fallbacks.cpp`, built with
`/DW32S_DLL`) and [ZSNES-N](https://github.com/horsepijjd/zsnes-n) (`win32s`). Check them out next to this
repository (`..\vc6-win32s-runtime`) or set `VC6W32S_RUNTIME`. A small example program, `example\hello.cpp`, is
built by `build.ps1`.

Why VC6 and not an older compiler: MSVC 4.0 (`C:\MSVC400`) and 4.2 (`C:\MSVC420`) were checked. They ship no C runtime
source, so the Win32s problems below could not be understood or worked around at the source level. VC6 ships the CRT
source, which is how the heap problem (fix 1) was found. VC6 was kept.

## Contents

| Path | Purpose |
| --- | --- |
| `src\w32srt.cpp`, `src\w32srt.h` | The runtime: import resolver, `GetVersionExA` fix, entry point and crash filter, trace log, replacements for missing APIs. |
| `tools\make-shims.ps1` | Generates and assembles `shims.obj` from your `imports.txt`. |
| `tools\set-pe-version.ps1` | Sets OS/subsystem version 3.10 and makes the import section writable. |
| `tools\check-imports.ps1` | Fails when an image imports something NT 3.1 or Win32s cannot resolve, or has the wrong alignment/relocations/version. |
| `tools\allowed-imports.txt` | `dll!function` pairs exported by both NT 3.1 and Win32s 1.25a (2048 entries). |
| `tools\make-allowed.ps1` | Regenerates `allowed-imports.txt` from the NT 3.1 SDK CD (`I386\*.DL_`, expanded) and the Win32s 1.25a setup files (`Setup\*.DL_`, expanded). |
| `tools\build-tools.ps1` | Finds VC6 (`C:\MSVC600\VC98\Bin\VCVARS32.BAT`), `DUMPBIN.EXE` and `ml.exe` (Visual Studio 2019 x86 host tool; any `ml.exe` that produces 32-bit COFF works). |
| `imports.sample.txt` | Example `imports.txt` covering every replacement in `w32srt.cpp` plus the imports of the VC6 CRT. |
| `example\hello.cpp`, `build.ps1` | GUI example and its build; `out\HELLO.EXE`. |

## The fixes and why

1. **System heap through `GetVersionExA`.** VC6 LIBC's `__heap_select` (heapinit.c) picks the V6 small-block heap on
   most systems. That heap reserves address space without committing it, which Win32s cannot do, so the program dies
   at startup. The only way to the plain system heap is a `GetVersionExA` result of Windows NT 5.0 or later.
   `W32s_GetVersionExA` (an `own` replacement) reports `VER_PLATFORM_WIN32_NT` 5.0 when `GetVersion()` shows
   Win32s (high bit set, low byte 3). Everywhere else it reports the real version. **Programs must detect Win32s
   only with `GetVersion()`** (`W32S_IS_WIN32S()` in `w32srt.h`); `GetVersionExA` lies on Win32s on purpose.
   Reporting `VER_PLATFORM_WIN32_WINDOWS` was tried and still crashed.
2. **Writable import section and version 3.10.** Win32s fills the import address table in place and rejects images
   whose import section is read-only (VC6 puts it in `.rdata`; WfW answers "Unexpected DOS error: 21"). The VC6 linker
   also refuses `/SUBSYSTEM:WINDOWS,3.10`, and NT 3.1 does not run images that ask for 4.0.
   `set-pe-version.ps1` patches OS and subsystem version to 3.10 and sets `IMAGE_SCN_MEM_WRITE` on the sections
   holding the import directory and the IAT.
3. **File alignment 0x200 and relocations.** VC6's default 0x1000 alignment (`/OPT:WIN98`) makes WfW fail with
   "Unexpected DOS error: 21". Link with `/OPT:NOWIN98`. Win32s loads all programs into one address space, so images
   must be relocatable: `/FIXED:NO`. `check-imports.ps1` fails the build otherwise.
4. **Missing imports through `__imp__` slots.** Functions that NT 3.1 or Win32s lack (including some the VC6 CRT
   itself imports, such as `LCMapStringA`, `GetStringTypeA`, `GetEnvironmentStringsW`) would stop the loader.
   `make-shims.ps1` reads `imports.txt` and emits `__imp__<name>@<n>` slots plus `_<name>@<n>` thunks into
   `shims.obj`, so the linker takes them from there instead of the import libraries. Two modes:
   `own` always uses `W32s_<name>`; `dyn` calls `W32sResolve` at the first call, which uses `GetProcAddress`
   and falls back to `W32s_<name>` (`fallback`) or to a stub returning a fixed value (stdcall arguments popped).
   `check-imports.ps1` then validates the remaining imports against `allowed-imports.txt`, the intersection of the
   NT 3.1 and Win32s 1.25a exports.
5. **USER32 stubs on Win32s.** Win32s exports the Windows 95 USER32 additions (`RegisterClassExA`, `SetScrollInfo`,
   `DrawEdge`, `GetSysColorBrush` ...) as stubs that fail instead of leaving them unexported, so `GetProcAddress`
   succeeds but the call does nothing. `W32sResolve` therefore ignores USER32.DLL on Win32s and always uses the
   replacement.
6. **Single-threaded CRT and entry point.** Win32s has no threads, so link LIBC (`/ML`). `/ENTRY:W32sEntry` installs
   a crash filter (logged by the trace) and then calls `WinMainCRTStartup`. DLLs have no such startup function:
   compile `w32srt.cpp` with `/DW32S_DLL` to leave `W32sEntry` out.
7. **Zeroed `.bss` and a committed stack (WinOS/2).** Win32s under WinOS/2 does not zero the uninitialized
   tail of writable sections (VirtualSize > SizeOfRawData), so static variables started with garbage. It also does
   not grow the stack past the committed size, so `__chkstk` probes of large stack frames crashed at start-up.
   - `W32sEntry` (and `W32sDllEntry` for DLLs, `/ENTRY:W32sDllEntry`) zeroes that tail before anything else
     runs, so the file carries no padding. The image is found by walking down from the entry code to its headers,
     because Win32s module handles are 16-bit handles. Section addresses are read either as RVAs or as absolute
     addresses, because Win32s rewrites the loaded section headers with absolute addresses. A DLL is zeroed only on
     its first attach, because Win32s shares one copy of a DLL's data between processes.
     (`set-pe-version.ps1 -PadBss` stores the zeros in the file instead, for programs that cannot use these entries.)
   - `set-pe-version.ps1 -StackCommit <bytes>` sets the commit. The default commits the whole reserve. With
     `[Win32s] Trace=1` the log reports the stack high-water mark (`stack: N KB used`; measured on Windows NT,
     not on Win32s), so the commit can be sized from real use. Keep large objects off the stack: VirtualNES-K's
     70 KB main frame object moved to the heap, its deepest use is 25 KB, and it commits 128 KB of 1 MB.
     UPX was considered for shrinking the padded files. It is not used: run-time zeroing needs no padding at all,
     and a packed image would itself depend on the loader zeroing its uncompressed section.
8. **Windows 95 RTM SHELL32.** NT 3.1 and Win32s export `StrStrIA`/`StrCmpNIA` from SHELL32, Windows 95 RTM does
   not, so `allowed-imports.txt` (NT 3.1 and Win32s only) does not catch them. `w32srt.cpp` replaces them.
9. **`AnimatePalette` on Win32s** leaves a window's logical palette unchanged even on 256-color displays. The
   replacement also sets the entries, so DIB_PAL_COLORS drawing after `RealizePalette` shows the colors.

## What `w32srt.cpp` contains

`W32sResolve`, `W32s_GetVersionExA`, `W32sEntry` and the crash filter, `W32sTrace`, `W32sLongNames`,
`lstrcpynA`, `CompareStringA`, `GetStringTypeA`, `LCMapStringA`, `GetPrivateProfileStructA`, `WritePrivateProfileStructA`,
`GetScrollInfo`, `SetScrollInfo`, `RegisterClassExA`, `DrawEdge`, `GetSysColorBrush`, `AnimatePalette`
and the shlwapi functions `PathCanonicalizeA`, `PathAppendA`, `PathUnquoteSpacesA`, `PathIsRelativeA`, `PathFindExtensionA`
(all named `W32s_<function>` where `imports.txt` refers to them).

**Trace.** With `[Win32s]` `Trace=1` in `<name>.INI`, `W32sTrace` appends to `<name>.LOG`, both next to the program.
`<name>` is the executable's file name without extension: `VNESK.EXE` uses `VNESK.INI` / `VNESK.LOG`, `HELLO.EXE`
uses `HELLO.INI` / `HELLO.LOG`. Inside a DLL the name is that of the host executable.

## Using it in another VC6 project

1. Copy `src\w32srt.cpp`, `src\w32srt.h` and the `tools\` folder (or add this repo as a submodule).
2. Copy `imports.sample.txt` to your `imports.txt` and add every import your program needs that NT 3.1 or Win32s
   lack (format: `dll function argbytes own|dyn missing`; `missing` is `fallback` or the value returned when absent).
   Anything you list as `own` or `dyn ... fallback` needs a `W32s_<name>` function (stdcall) in `w32srt.cpp` or your code.
3. Build:
   ```powershell
   & tools\make-shims.ps1 -Spec imports.txt -Output obj\shims.obj     # -Only kernel32,user32 for a DLL that needs just the CRT shims
   ```
   ```
   cl /nologo /c /O2 /ML /GX /W3 /DWIN32 /D_WINDOWS /DNDEBUG /D_MBCS /I src  yourfiles.cpp src\w32srt.cpp
   link /nologo /SUBSYSTEM:WINDOWS /FIXED:NO /OPT:NOWIN98 /ENTRY:W32sEntry /MACHINE:I386 /OUT:PROG.EXE ^
        yourfiles.obj w32srt.obj shims.obj kernel32.lib user32.lib gdi32.lib ...
   ```
   For a DLL: `/DW32S_DLL` when compiling `w32srt.cpp`, `/DLL` instead of `/ENTRY:W32sEntry`, and use `/MT`
   (as kailleraclient-w32s does) or `/ML`.
   ```powershell
   tools\set-pe-version.ps1 -Path PROG.EXE
   tools\check-imports.ps1 -Path PROG.EXE        # -Allow 'dll!function' for imports you checked yourself
   ```
4. Detect Win32s with `GetVersion()` only, never with `GetVersionExA`. Use 8.3 file names (Windows 3.1 and NT 3.1 on FAT).
5. `build.ps1` is a complete, working example of these steps.

The build uses VC6's `/ML` (not `/MT`) for programs, so the CRT has no thread support at all.

## Building and testing the example

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1 -Run
```

`-VC6` and `-Assembler` override the tool locations. `out\HELLO.EXE` shows a window and a message box, runs a
`malloc`/`new` stress loop and checks `GetVersionExA` against `GetVersion()`. `HELLO.EXE /auto` closes the
message box and the window by itself, writes `HELLO.TXT` and exits with 0 (2: heap stress failed, 3: version check failed).
`-Run` fails unless the exit code is 0. This was tested on the host (modern Windows); the Win32s/NT 3.1 behaviour is
what the consumers verified in their VMs. In `/auto` mode the message box is dismissed with `EndDialog`, which has not been tried on Win32s itself.
