// w32srt.h: declarations for programs that use the Win32s runtime (w32srt.cpp).
#ifndef W32SRT_H
#define W32SRT_H
#include <windows.h>

#ifdef __cplusplus
extern "C" {
#endif

// Appends a line to <program>.LOG when <program>.INI has [Win32s] Trace=1.
void W32sTrace(const char* format, ...);

// TRUE when the volume holding path (NULL: current directory) supports long file names.
BOOL W32sLongNames(LPCSTR path);

#ifdef __cplusplus
}
#endif

// TRUE on Win32s. Use this, not GetVersionExA: the runtime makes GetVersionExA report Windows NT 5.0.
#define W32S_IS_WIN32S() ((GetVersion() & 0x80000000UL) && LOBYTE(LOWORD(GetVersion())) == 3)

#endif
