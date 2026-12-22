// HELLO: Win32 GUI test program for the VC6 Win32s runtime (w32srt).
//   HELLO.EXE          window and message box, closes when you dismiss them
//   HELLO.EXE /auto    no user interaction: the message box and the window close themselves.
//                      Exit code 0 = all checks passed, 2 = heap stress failed, 3 = version check failed.
// /auto also writes the results to HELLO.TXT next to the program.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "w32srt.h"

static bool automatic = false;
static char report[2048];

static void Note(const char* format, ...)
{
	char line[256];
	va_list args;
	va_start(args, format);
	vsprintf(line, format, args);
	va_end(args);
	if (strlen(report) + strlen(line) + 3 < sizeof(report)) { strcat(report, line); strcat(report, "\r\n"); }
	W32sTrace("%s", line);
}

// GetVersionExA must work and agree with GetVersion(). On Win32s the runtime reports Windows NT 5.0
// (so the C runtime uses the system heap); the program itself detects Win32s with GetVersion().
static bool CheckVersion()
{
	DWORD raw = GetVersion();
	bool win32s = W32S_IS_WIN32S() != 0;
	OSVERSIONINFOA info;
	memset(&info, 0, sizeof(info));
	info.dwOSVersionInfoSize = sizeof(info);
	if (!GetVersionExA(&info)) { Note("GetVersionExA failed"); return false; }
	Note("GetVersion %08lX (%s); GetVersionExA %lu.%lu platform %lu",
	     raw, win32s ? "Win32s" : (raw & 0x80000000UL) ? "Windows 95 family" : "Windows NT", info.dwMajorVersion, info.dwMinorVersion, info.dwPlatformId);
	if (win32s) return info.dwPlatformId == VER_PLATFORM_WIN32_NT && info.dwMajorVersion == 5 && info.dwMinorVersion == 0;
	return info.dwPlatformId == ((raw & 0x80000000UL) ? VER_PLATFORM_WIN32_WINDOWS : VER_PLATFORM_WIN32_NT);
}

struct Node { Node* next; unsigned size; unsigned char fill; };

static bool Stress()
{
	unsigned seed = 12345;
	void* blocks[64];
	unsigned sizes[64];
	memset(blocks, 0, sizeof(blocks));
	int round, i;
	for (round = 0; round < 2000; ++round) {
		seed = seed * 1103515245UL + 12345;
		i = (seed >> 16) % 64;
		if (blocks[i]) {
			unsigned char* p = (unsigned char*)blocks[i];
			unsigned k;
			for (k = 0; k < sizes[i]; ++k) if (p[k] != (unsigned char)i) { Note("heap corruption in block %d at %u", i, k); return false; }
			free(blocks[i]);
			blocks[i] = NULL;
		} else {
			sizes[i] = (seed >> 8) % (round % 10 == 0 ? 70000 : 600) + 1;   // small and large (above the small-block limit)
			blocks[i] = malloc(sizes[i]);
			if (!blocks[i]) { Note("malloc(%u) failed", sizes[i]); return false; }
			memset(blocks[i], i, sizes[i]);
		}
	}
	for (i = 0; i < 64; ++i) free(blocks[i]);
	// new/delete: a linked list of 3000 nodes with sizes 1..257 bytes
	Node* head = NULL;
	int n;
	for (n = 0; n < 3000; ++n) {
		unsigned size = (unsigned)(n % 257) + 1;
		Node* node = (Node*)new unsigned char[sizeof(Node) + size];
		node->next = head; node->size = size; node->fill = (unsigned char)n;
		memset(node + 1, node->fill, size);
		head = node;
	}
	bool ok = true;
	while (head) {
		Node* node = head;
		head = node->next;
		unsigned char* data = (unsigned char*)(node + 1);
		unsigned k;
		for (k = 0; k < node->size; ++k) if (data[k] != node->fill) ok = false;
		delete[] (unsigned char*)node;
	}
	if (!ok) Note("new/delete data corrupted");
	char* text = new char[100];
	strcpy(text, "stress ok");
	Note("%s: malloc/free 2000 rounds, new/delete 3000 nodes", text);
	delete[] text;
	return ok;
}

static LRESULT CALLBACK WndProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam)
{
	switch (message) {
	case WM_PAINT: {
		PAINTSTRUCT ps;
		HDC dc = BeginPaint(window, &ps);
		RECT rect;
		GetClientRect(window, &rect);
		DrawText(dc, "Hello from VC6 on Win32s", -1, &rect, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
		EndPaint(window, &ps);
		return 0;
	}
	case WM_DESTROY:
		PostQuitMessage(0);
		return 0;
	}
	return DefWindowProc(window, message, wparam, lparam);
}

// /auto: dismiss the message box (class #32770), later close the main window.
static HWND mainWindow;
static int ticks;
static void CALLBACK AutoTimer(HWND, UINT, UINT, DWORD)
{
	++ticks;
	W32sTrace("timer %d", ticks);
	HWND box = FindWindow("#32770", "HELLO");
	if (box) { W32sTrace("box %08lX", (DWORD)box); EndDialog(box, IDOK); }
	else if (ticks > 2 && mainWindow) PostMessage(mainWindow, WM_CLOSE, 0, 0);
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE, LPSTR commandLine, int show)
{
	automatic = strstr(commandLine, "/auto") != NULL;
	int code = 0;
	W32sTrace("HELLO started, command line \"%s\"", commandLine);
	if (!Stress()) code = 2;
	else if (!CheckVersion()) code = 3;

	WNDCLASS wc;
	memset(&wc, 0, sizeof(wc));
	wc.lpfnWndProc = WndProc;
	wc.hInstance = instance;
	wc.hCursor = LoadCursor(NULL, IDC_ARROW);
	wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
	wc.lpszClassName = "HelloW32s";
	if (!RegisterClass(&wc)) return 4;
	mainWindow = CreateWindow("HelloW32s", "HELLO - VC6 Win32s runtime", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 400, 200, NULL, NULL, instance, NULL);
	if (!mainWindow) return 5;
	ShowWindow(mainWindow, show);
	UpdateWindow(mainWindow);

	if (automatic) SetTimer(NULL, 1, 300, (TIMERPROC)AutoTimer);
	char text[300];
	sprintf(text, "Heap stress: %s\nVersion check: %s\n\n%s", code == 2 ? "FAILED" : "ok", code == 3 ? "FAILED" : "ok", report);
	MessageBox(mainWindow, text, "HELLO", MB_OK | (code ? MB_ICONERROR : MB_ICONINFORMATION));

	MSG msg;
	while (GetMessage(&msg, NULL, 0, 0)) {
		TranslateMessage(&msg);
		DispatchMessage(&msg);
	}
	if (automatic) {
		char path[MAX_PATH];
		DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
		while (n && path[n - 1] != '\\') --n;
		strcpy(path + n, "HELLO.TXT");
		FILE* f = fopen(path, "w");
		if (f) { fprintf(f, "%sexit code %d\n", report, code); fclose(f); }
	}
	return code;
}
