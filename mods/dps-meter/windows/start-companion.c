#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>

/* Lua can call this entry point without the launcher linking against Lua. */
struct lua_State;
static const int module_marker = 0;

__declspec(dllexport) int launch_companion(struct lua_State *lua)
{
    (void)lua;
    HMODULE module;
    wchar_t directory[MAX_PATH];
    wchar_t system_directory[MAX_PATH];
    wchar_t powershell[MAX_PATH];
    wchar_t command[2 * MAX_PATH + 256];

    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                            GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCWSTR)&module_marker, &module)) {
        return 0;
    }
    DWORD length = GetModuleFileNameW(module, directory, MAX_PATH);
    UINT system_length = GetSystemDirectoryW(system_directory, MAX_PATH);
    if (!length || length >= MAX_PATH || !system_length || system_length >= MAX_PATH) {
        return 0;
    }
    wchar_t *separator = wcsrchr(directory, L'\\');
    if (!separator) {
        return 0;
    }
    *separator = L'\0';

    if (swprintf(powershell, MAX_PATH, L"%ls\\WindowsPowerShell\\v1.0\\powershell.exe",
                 system_directory) < 0 ||
        swprintf(command, sizeof(command) / sizeof(command[0]),
                 L"\"%ls\" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned"
                 L" -File \"%ls\\start-pairing.ps1\" -GameId %lu",
                 powershell, directory, GetCurrentProcessId()) < 0) {
        return 0;
    }

    STARTUPINFOW startup = {0};
    PROCESS_INFORMATION process;
    startup.cb = sizeof(startup);
    if (CreateProcessW(powershell, command, NULL, NULL, FALSE, CREATE_NO_WINDOW,
                       NULL, NULL, &startup, &process)) {
        CloseHandle(process.hThread);
        CloseHandle(process.hProcess);
    }
    return 0;
}
