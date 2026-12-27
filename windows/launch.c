// Portable Windows entry point. Load the reader from its own runtime folder.
// Forward the original Unicode arguments and working directory (relative paths).
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

static WCHAR child[32768], command[32768];
static STARTUPINFOW si = { .cb = sizeof(STARTUPINFOW) };
static PROCESS_INFORMATION pi;

void WINAPI start(void) {
    DWORD n = GetModuleFileNameW(NULL, child, ARRAYSIZE(child));
    if (n && n < ARRAYSIZE(child)) {
        while (n && child[n-1] != L'\\') --n;
        if (n && n + ARRAYSIZE(L"bin\\Bloodslide.exe") <= ARRAYSIZE(child)) {
            lstrcpyW(child + n, L"bin\\Bloodslide.exe");
            lstrcpynW(command, GetCommandLineW(), ARRAYSIZE(command));
            if (CreateProcessW(child, command, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) {
                CloseHandle(pi.hThread);
                CloseHandle(pi.hProcess);
                ExitProcess(0);
            }
        }
    }
    MessageBoxW(NULL, L"无法启动 Bloodslide。请完整解压便携包，保留 bin 和其他子目录。"
                L"\n\nPlease extract the entire portable folder before opening Bloodslide.",
                L"Bloodslide", MB_OK | MB_ICONERROR);
    ExitProcess(1);
}
