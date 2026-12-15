#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR args, int show) {
    wchar_t executable[32768];
    DWORD length = GetModuleFileNameW(NULL, executable, ARRAYSIZE(executable));
    if (!length || length >= ARRAYSIZE(executable) - 32) return 1;
    wchar_t *file = wcsrchr(executable, L'\\');
    if (!file) return 1;
    wcscpy(file + 1, L"runtime\\pythonw.exe");
    wchar_t command[32768];
    if (swprintf(command, ARRAYSIZE(command), L"\"%ls\" -B \"%.*ls\\app\\main.py\"",
                 executable, (int)(file - executable), executable) < 0) return 1;
    STARTUPINFOW startup = { .cb = sizeof(startup) };
    PROCESS_INFORMATION process = {0};
    if (!CreateProcessW(executable, command, NULL, NULL, FALSE, 0, NULL, NULL, &startup, &process)) {
        MessageBoxW(NULL, L"Extract the entire Micro-Pandora folder before opening the player.",
                    L"Micro-Pandora", MB_ICONERROR);
        return 1;
    }
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return 0;
}
