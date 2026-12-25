/*
 * gh-accounts Windows launcher.
 *
 * winget only accepts .exe files as portable installers, so this small native
 * program is shipped as bin\gh-accounts.exe next to bin\gh-accounts.ps1.
 * It locates gh-accounts.ps1 in its own directory, runs it with PowerShell 7
 * (pwsh.exe) when available, otherwise Windows PowerShell (powershell.exe),
 * forwards every argument unchanged, and returns the script's exit code.
 *
 * Build (cross-compiled, see scripts/build-windows-launcher.sh):
 *   x86_64-w64-mingw32-gcc -municode -O2 -s -static -o gh-accounts.exe gh-accounts.c
 */
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static void fail(const wchar_t *message) {
    fwprintf(stderr, L"gh-accounts: %ls\n", message);
}

/* Directory containing this executable, with symlinks resolved. */
static wchar_t *launcher_directory(void) {
    DWORD size = MAX_PATH;
    wchar_t *path = NULL;
    for (;;) {
        wchar_t *grown = (wchar_t *)realloc(path, size * sizeof(wchar_t));
        if (!grown) { free(path); return NULL; }
        path = grown;
        DWORD len = GetModuleFileNameW(NULL, path, size);
        if (len == 0) { free(path); return NULL; }
        if (len < size - 1) break;
        size *= 2;
    }

    /* Resolve symlinks (winget may expose the exe through its Links folder). */
    HANDLE h = CreateFileW(path, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        DWORD need = GetFinalPathNameByHandleW(h, NULL, 0, FILE_NAME_NORMALIZED);
        if (need > 0) {
            wchar_t *final_path = (wchar_t *)malloc((need + 1) * sizeof(wchar_t));
            if (final_path && GetFinalPathNameByHandleW(h, final_path, need + 1, FILE_NAME_NORMALIZED) > 0) {
                wchar_t *start = final_path;
                if (wcsncmp(start, L"\\\\?\\UNC\\", 8) == 0) {
                    start += 6;
                    start[0] = L'\\';
                } else if (wcsncmp(start, L"\\\\?\\", 4) == 0) {
                    start += 4;
                }
                wchar_t *copy = _wcsdup(start);
                if (copy) { free(path); path = copy; }
            }
            free(final_path);
        }
        CloseHandle(h);
    }

    wchar_t *slash = wcsrchr(path, L'\\');
    wchar_t *fslash = wcsrchr(path, L'/');
    if (fslash && (!slash || fslash > slash)) slash = fslash;
    if (slash) *slash = L'\0';
    return path;
}

static int file_exists(const wchar_t *path) {
    DWORD attrs = GetFileAttributesW(path);
    return attrs != INVALID_FILE_ATTRIBUTES && !(attrs & FILE_ATTRIBUTE_DIRECTORY);
}

/* Prefer PowerShell 7 on PATH, then Windows PowerShell. */
static wchar_t *find_powershell(void) {
    wchar_t found[MAX_PATH];
    if (SearchPathW(NULL, L"pwsh.exe", NULL, MAX_PATH, found, NULL) > 0) {
        return _wcsdup(found);
    }
    if (SearchPathW(NULL, L"powershell.exe", NULL, MAX_PATH, found, NULL) > 0) {
        return _wcsdup(found);
    }
    wchar_t sysdir[MAX_PATH];
    UINT n = GetSystemDirectoryW(sysdir, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
        size_t cap = (size_t)n + 64;
        wchar_t *candidate = (wchar_t *)malloc(cap * sizeof(wchar_t));
        if (candidate) {
            swprintf(candidate, cap, L"%ls\\WindowsPowerShell\\v1.0\\powershell.exe", sysdir);
            if (file_exists(candidate)) return candidate;
            free(candidate);
        }
    }
    return NULL;
}

static int grow(wchar_t **buf, size_t *cap, size_t needed) {
    if (needed <= *cap) return 1;
    while (*cap < needed) *cap *= 2;
    wchar_t *grown = (wchar_t *)realloc(*buf, *cap * sizeof(wchar_t));
    if (!grown) return 0;
    *buf = grown;
    return 1;
}

/* Append arg to the command line using the CommandLineToArgvW quoting rules. */
static void append_quoted(wchar_t **buf, size_t *len, size_t *cap, const wchar_t *arg) {
    size_t arglen = wcslen(arg);
    if (!grow(buf, cap, *len + arglen * 2 + 4)) return;
    int quote = arglen == 0 || wcspbrk(arg, L" \t\n\v\"") != NULL;
    if (quote) (*buf)[(*len)++] = L'"';
    size_t backslashes = 0;
    for (const wchar_t *p = arg; *p; p++) {
        if (*p == L'\\') {
            backslashes++;
            continue;
        }
        if (*p == L'"') {
            for (size_t i = 0; i < backslashes * 2 + 1; i++) (*buf)[(*len)++] = L'\\';
            (*buf)[(*len)++] = L'"';
        } else {
            for (size_t i = 0; i < backslashes; i++) (*buf)[(*len)++] = L'\\';
            (*buf)[(*len)++] = *p;
        }
        backslashes = 0;
    }
    if (quote) {
        for (size_t i = 0; i < backslashes * 2; i++) (*buf)[(*len)++] = L'\\';
        (*buf)[(*len)++] = L'"';
    } else {
        for (size_t i = 0; i < backslashes; i++) (*buf)[(*len)++] = L'\\';
    }
    (*buf)[*len] = L'\0';
}

static void append_raw(wchar_t **buf, size_t *len, size_t *cap, const wchar_t *text) {
    size_t n = wcslen(text);
    if (!grow(buf, cap, *len + n + 1)) return;
    memcpy(*buf + *len, text, (n + 1) * sizeof(wchar_t));
    *len += n;
}

int wmain(int argc, wchar_t **argv) {
    wchar_t *dir = launcher_directory();
    if (!dir) {
        fail(L"cannot determine the launcher directory.");
        return 1;
    }

    size_t dlen = wcslen(dir);
    wchar_t *script = (wchar_t *)malloc((dlen + 32) * sizeof(wchar_t));
    if (!script) return 1;
    swprintf(script, dlen + 32, L"%ls\\gh-accounts.ps1", dir);
    if (!file_exists(script)) {
        fwprintf(stderr, L"gh-accounts: cannot find %ls\n", script);
        return 1;
    }

    wchar_t *shell = find_powershell();
    if (!shell) {
        fail(L"PowerShell was not found (looked for pwsh.exe and powershell.exe).");
        return 1;
    }

    size_t cap = 1024, len = 0;
    wchar_t *cmdline = (wchar_t *)malloc(cap * sizeof(wchar_t));
    if (!cmdline) return 1;
    cmdline[0] = L'\0';
    append_quoted(&cmdline, &len, &cap, shell);
    append_raw(&cmdline, &len, &cap, L" -NoProfile -ExecutionPolicy Bypass -File ");
    append_quoted(&cmdline, &len, &cap, script);
    for (int i = 1; i < argc; i++) {
        append_raw(&cmdline, &len, &cap, L" ");
        append_quoted(&cmdline, &len, &cap, argv[i]);
    }

    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof(si));
    ZeroMemory(&pi, sizeof(pi));
    si.cb = sizeof(si);

    if (!CreateProcessW(shell, cmdline, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) {
        fwprintf(stderr, L"gh-accounts: failed to start %ls (error %lu)\n", shell, GetLastError());
        return 1;
    }
    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess);

    free(cmdline);
    free(shell);
    free(script);
    free(dir);
    return (int)code;
}
