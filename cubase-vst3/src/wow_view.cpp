#include "wow_view.h"
#include "workbench_identity.h"

#include "pluginterfaces/gui/iplugview.h"

#include <cstring>

#ifdef _WIN32
#include <algorithm>
#include <cwctype>
#include <iterator>
#include <cwchar>
#include <filesystem>
#include <sstream>
#include <vector>
#endif

namespace Steinberg::Vst {

WowView::WowView() : CPluginView(nullptr)
{
    rect = ViewRect(0, 0, 1024, 640);
}

WowView::~WowView()
{
#ifdef _WIN32
    destroyNativeView();
    forgetOwnedProcess();
#endif
}

tresult PLUGIN_API WowView::isPlatformTypeSupported(FIDString type)
{
#ifdef _WIN32
    return type && std::strcmp(type, kPlatformTypeHWND) == 0 ? kResultTrue : kResultFalse;
#else
    (void)type;
    return kResultFalse;
#endif
}

tresult PLUGIN_API WowView::attached(void* parent, FIDString type)
{
#ifdef _WIN32
    if (!parent || isPlatformTypeSupported(type) != kResultTrue)
        return kInvalidArgument;
    systemWindow = parent;
    return createNativeView(static_cast<HWND>(parent)) ? kResultTrue : kResultFalse;
#else
    (void)parent;
    (void)type;
    return kResultFalse;
#endif
}

tresult PLUGIN_API WowView::removed()
{
#ifdef _WIN32
    destroyNativeView();
#endif
    systemWindow = nullptr;
    return kResultTrue;
}

tresult PLUGIN_API WowView::onSize(ViewRect* newSize)
{
    if (!newSize)
        return kInvalidArgument;
    rect = *newSize;
#ifdef _WIN32
    layout();
#endif
    return kResultTrue;
}

tresult PLUGIN_API WowView::checkSizeConstraint(ViewRect* r)
{
    if (!r)
        return kInvalidArgument;
    constexpr int32 minW = 640;
    constexpr int32 minH = 360;
    if (r->getWidth() < minW) r->right = r->left + minW;
    if (r->getHeight() < minH) r->bottom = r->top + minH;
    return kResultTrue;
}

#ifdef _WIN32
namespace {
constexpr wchar_t kWindowClass[] = L"WoWInCubaseViewportClass";
constexpr wchar_t kRegistryPath[] = L"Software\\taylorjamesfrey\\WoWInCubase";
constexpr int kToolbarHeight = 42;

std::wstring quoteArg(const std::wstring& value)
{
    if (value.empty()) return L"\"\"";
    if (value.find_first_of(L" \t\"") == std::wstring::npos) return value;
    std::wstring out = L"\"";
    unsigned backslashes = 0;
    for (wchar_t ch : value)
    {
        if (ch == L'\\') { ++backslashes; continue; }
        if (ch == L'\"')
        {
            out.append(backslashes * 2 + 1, L'\\');
            out.push_back(L'\"');
            backslashes = 0;
            continue;
        }
        out.append(backslashes, L'\\');
        backslashes = 0;
        out.push_back(ch);
    }
    out.append(backslashes * 2, L'\\');
    out.push_back(L'\"');
    return out;
}

std::wstring envString(const wchar_t* name)
{
    const DWORD needed = GetEnvironmentVariableW(name, nullptr, 0);
    if (needed == 0) return {};
    std::vector<wchar_t> data(needed);
    if (!GetEnvironmentVariableW(name, data.data(), needed)) return {};
    return std::wstring(data.data());
}

bool fileExists(const std::wstring& path)
{
    if (path.empty()) return false;
    const DWORD attrs = GetFileAttributesW(path.c_str());
    return attrs != INVALID_FILE_ATTRIBUTES && !(attrs & FILE_ATTRIBUTE_DIRECTORY);
}
}

LRESULT CALLBACK WowView::windowProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
    WowView* self = reinterpret_cast<WowView*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_NCCREATE)
    {
        auto* create = reinterpret_cast<CREATESTRUCTW*>(lParam);
        self = static_cast<WowView*>(create->lpCreateParams);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
    }

    if (self)
    {
        switch (msg)
        {
            case WM_COMMAND:
                switch (LOWORD(wParam))
                {
                    case kLaunchButton: self->launchOrAttach(); return 0;
                    case kDetachButton: self->detachGameWindow(); return 0;
                    case kCloseButton: self->closeGameWindow(); return 0;
                }
                break;
            case WM_SIZE:
                self->layout();
                return 0;
            case WM_TIMER:
                if (wParam == kPollTimer) self->pollForWindow();
                return 0;
            case WM_CTLCOLORSTATIC:
                SetTextColor(reinterpret_cast<HDC>(wParam), RGB(225, 225, 235));
                SetBkColor(reinterpret_cast<HDC>(wParam), RGB(18, 18, 24));
                return reinterpret_cast<LRESULT>(GetStockObject(DC_BRUSH));
            case WM_ERASEBKGND:
            {
                RECT r {};
                GetClientRect(hwnd, &r);
                HDC dc = reinterpret_cast<HDC>(wParam);
                SetDCBrushColor(dc, RGB(18, 18, 24));
                FillRect(dc, &r, reinterpret_cast<HBRUSH>(GetStockObject(DC_BRUSH)));
                return 1;
            }
            default: break;
        }
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

bool WowView::createNativeView(HWND parent)
{
    static bool registered = false;
    if (!registered)
    {
        WNDCLASSW wc {};
        wc.lpfnWndProc = WowView::windowProc;
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.lpszClassName = kWindowClass;
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.hbrBackground = nullptr;
        if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
            return false;
        registered = true;
    }

    nativeWindow_ = CreateWindowExW(0, kWindowClass, L"WoW in Cubase",
        WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN | WS_CLIPSIBLINGS,
        0, 0, rect.getWidth(), rect.getHeight(), parent, nullptr, GetModuleHandleW(nullptr), this);
    if (!nativeWindow_) return false;

    const HFONT font = static_cast<HFONT>(GetStockObject(DEFAULT_GUI_FONT));
    launchButton_ = CreateWindowExW(0, L"BUTTON", L"Launch / Attach WoW", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
        8, 8, 150, 28, nativeWindow_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kLaunchButton)), GetModuleHandleW(nullptr), nullptr);
    detachButton_ = CreateWindowExW(0, L"BUTTON", L"Detach", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
        166, 8, 80, 28, nativeWindow_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kDetachButton)), GetModuleHandleW(nullptr), nullptr);
    closeButton_ = CreateWindowExW(0, L"BUTTON", L"Close WoW", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
        254, 8, 90, 28, nativeWindow_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kCloseButton)), GetModuleHandleW(nullptr), nullptr);
    statusLabel_ = CreateWindowExW(0, L"STATIC", L"Ready", WS_CHILD | WS_VISIBLE | SS_LEFT,
        356, 12, 650, 22, nativeWindow_, nullptr, GetModuleHandleW(nullptr), nullptr);

    for (HWND c : {launchButton_, detachButton_, closeButton_, statusLabel_})
        if (c) SendMessageW(c, WM_SETFONT, reinterpret_cast<WPARAM>(font), TRUE);

    std::wstringstream ss;
    ss << L"Workbench " << wowcubase::workbench::kLogicalName << L"  SHA-256 "
       << L"af52b4bd0794...";
    setStatus(ss.str());
    layout();
    return true;
}

void WowView::destroyNativeView()
{
    if (nativeWindow_)
    {
        KillTimer(nativeWindow_, kPollTimer);
        detachGameWindow();
        DestroyWindow(nativeWindow_);
    }
    nativeWindow_ = launchButton_ = detachButton_ = closeButton_ = statusLabel_ = nullptr;
}

void WowView::layout()
{
    if (!nativeWindow_) return;
    const int w = std::max(1, rect.getWidth());
    const int h = std::max(1, rect.getHeight());
    SetWindowPos(nativeWindow_, nullptr, 0, 0, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
    if (statusLabel_)
        SetWindowPos(statusLabel_, nullptr, 356, 12, std::max(80, w - 364), 22, SWP_NOZORDER | SWP_NOACTIVATE);
    if (gameWindow_ && IsWindow(gameWindow_))
        SetWindowPos(gameWindow_, nullptr, 0, kToolbarHeight, w, std::max(1, h - kToolbarHeight), SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

void WowView::setStatus(const std::wstring& text)
{
    if (statusLabel_) SetWindowTextW(statusLabel_, text.c_str());
}

std::wstring WowView::readRegistryString(const wchar_t* name) const
{
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, kRegistryPath, 0, KEY_READ, &key) != ERROR_SUCCESS)
        return {};
    DWORD type = 0;
    DWORD bytes = 0;
    if (RegQueryValueExW(key, name, nullptr, &type, nullptr, &bytes) != ERROR_SUCCESS ||
        (type != REG_SZ && type != REG_EXPAND_SZ) || bytes < sizeof(wchar_t))
    {
        RegCloseKey(key);
        return {};
    }
    std::vector<wchar_t> value(bytes / sizeof(wchar_t) + 1, L'\0');
    if (RegQueryValueExW(key, name, nullptr, &type, reinterpret_cast<BYTE*>(value.data()), &bytes) != ERROR_SUCCESS)
    {
        RegCloseKey(key);
        return {};
    }
    RegCloseKey(key);
    std::wstring result(value.data());
    if (type == REG_EXPAND_SZ)
    {
        const DWORD need = ExpandEnvironmentStringsW(result.c_str(), nullptr, 0);
        if (need)
        {
            std::vector<wchar_t> expanded(need);
            if (ExpandEnvironmentStringsW(result.c_str(), expanded.data(), need))
                result.assign(expanded.data());
        }
    }
    return result;
}

std::wstring WowView::resolveWowExe() const
{
    const std::wstring reg = readRegistryString(L"WowExe");
    if (fileExists(reg)) return reg;
    const std::wstring env = envString(L"WOW_CUBASE_EXE");
    if (fileExists(env)) return env;

    const wchar_t* defaults[] = {
        L"Z:\\mnt\\data\\workspace\\wow-private-server\\client\\ChromieCraft_3.3.5a\\Wow.exe",
        L"C:\\wow-private-server\\client\\ChromieCraft_3.3.5a\\Wow.exe"
    };
    for (const wchar_t* candidate : defaults)
        if (fileExists(candidate)) return candidate;
    return {};
}

std::wstring WowView::resolveWowArgs() const
{
    std::wstring value = readRegistryString(L"WowArgs");
    if (!value.empty()) return value;
    return envString(L"WOW_CUBASE_ARGS");
}

bool WowView::isLikelyWowWindow(HWND hwnd)
{
    if (!IsWindowVisible(hwnd) || GetWindow(hwnd, GW_OWNER) != nullptr) return false;
    wchar_t title[512] {};
    wchar_t klass[256] {};
    GetWindowTextW(hwnd, title, static_cast<int>(std::size(title)));
    GetClassNameW(hwnd, klass, static_cast<int>(std::size(klass)));
    std::wstring t(title), k(klass);
    auto lower = [] (wchar_t c) { return static_cast<wchar_t>(std::towlower(c)); };
    std::transform(t.begin(), t.end(), t.begin(), lower);
    std::transform(k.begin(), k.end(), k.begin(), lower);
    return t.find(L"world of warcraft") != std::wstring::npos || k.find(L"gxwindow") != std::wstring::npos;
}

BOOL CALLBACK WowView::enumWindowsForProcess(HWND hwnd, LPARAM lParam)
{
    auto* self = reinterpret_cast<WowView*>(lParam);
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid == self->expectedPid_ && isLikelyWowWindow(hwnd))
    {
        self->gameWindow_ = hwnd;
        return FALSE;
    }
    return TRUE;
}

BOOL CALLBACK WowView::enumWindowsForExistingWoW(HWND hwnd, LPARAM lParam)
{
    auto* self = reinterpret_cast<WowView*>(lParam);
    if (isLikelyWowWindow(hwnd))
    {
        self->gameWindow_ = hwnd;
        return FALSE;
    }
    return TRUE;
}

void WowView::launchOrAttach()
{
    if (gameWindow_ && IsWindow(gameWindow_))
    {
        setStatus(L"WoW is already attached.");
        return;
    }

    gameWindow_ = nullptr;
    EnumWindows(enumWindowsForExistingWoW, reinterpret_cast<LPARAM>(this));
    if (gameWindow_)
    {
        HWND existing = gameWindow_;
        gameWindow_ = nullptr;
        attachExistingWindow(existing, false);
        return;
    }

    const std::wstring exe = resolveWowExe();
    if (exe.empty())
    {
        setStatus(L"Wow.exe not found. Run scripts/configure-wow-path.ps1 or restore the binary Workbench.");
        return;
    }

    std::wstring cmd = quoteArg(exe);
    const std::wstring args = resolveWowArgs();
    if (!args.empty()) { cmd.push_back(L' '); cmd += args; }
    std::vector<wchar_t> mutableCmd(cmd.begin(), cmd.end());
    mutableCmd.push_back(L'\0');

    std::filesystem::path exePath(exe);
    std::wstring cwd = exePath.parent_path().wstring();
    STARTUPINFOW si {};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi {};
    if (!CreateProcessW(exe.c_str(), mutableCmd.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        cwd.empty() ? nullptr : cwd.c_str(), &si, &pi))
    {
        std::wstringstream ss;
        ss << L"CreateProcess failed (" << GetLastError() << L").";
        setStatus(ss.str());
        return;
    }

    forgetOwnedProcess();
    processInfo_ = pi;
    expectedPid_ = pi.dwProcessId;
    ownsProcess_ = true;
    WaitForInputIdle(pi.hProcess, 5000);
    setStatus(L"WoW launched; waiting for game window...");
    SetTimer(nativeWindow_, kPollTimer, 250, nullptr);
    pollForWindow();
}

void WowView::pollForWindow()
{
    if (gameWindow_ && IsWindow(gameWindow_)) return;
    if (ownsProcess_ && processInfo_.hProcess && WaitForSingleObject(processInfo_.hProcess, 0) == WAIT_OBJECT_0)
    {
        KillTimer(nativeWindow_, kPollTimer);
        setStatus(L"WoW process exited before a window could be attached.");
        forgetOwnedProcess();
        return;
    }
    gameWindow_ = nullptr;
    if (expectedPid_) EnumWindows(enumWindowsForProcess, reinterpret_cast<LPARAM>(this));
    if (gameWindow_)
    {
        KillTimer(nativeWindow_, kPollTimer);
        HWND found = gameWindow_;
        gameWindow_ = nullptr;
        attachExistingWindow(found, ownsProcess_);
    }
}

void WowView::attachExistingWindow(HWND candidate, bool ownedProcess)
{
    if (!candidate || !IsWindow(candidate) || !nativeWindow_) return;
    originalParent_ = GetParent(candidate);
    originalStyle_ = GetWindowLongPtrW(candidate, GWL_STYLE);
    originalExStyle_ = GetWindowLongPtrW(candidate, GWL_EXSTYLE);

    SetLastError(0);
    HWND oldParent = SetParent(candidate, nativeWindow_);
    if (!oldParent && GetLastError() != 0)
    {
        gameWindow_ = nullptr;
        setStatus(L"WoW is running externally; the host/Wine window rejected embedding.");
        return;
    }

    LONG_PTR style = originalStyle_;
    style &= ~(WS_POPUP | WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU);
    style |= WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | WS_CLIPCHILDREN;
    SetWindowLongPtrW(candidate, GWL_STYLE, style);
    SetWindowLongPtrW(candidate, GWL_EXSTYLE, originalExStyle_ & ~WS_EX_APPWINDOW);
    gameWindow_ = candidate;
    ownsProcess_ = ownedProcess;
    layout();
    SetFocus(gameWindow_);
    setStatus(L"WoW attached inside Cubase. Closing the plug-in editor detaches it without killing the game.");
}

void WowView::detachGameWindow()
{
    if (!gameWindow_ || !IsWindow(gameWindow_))
    {
        gameWindow_ = nullptr;
        return;
    }
    HWND game = gameWindow_;
    gameWindow_ = nullptr;
    SetWindowLongPtrW(game, GWL_STYLE, originalStyle_);
    SetWindowLongPtrW(game, GWL_EXSTYLE, originalExStyle_);
    SetParent(game, originalParent_);
    SetWindowPos(game, HWND_TOP, 100, 100, 1280, 720, SWP_SHOWWINDOW | SWP_FRAMECHANGED);
    setStatus(L"WoW detached; game remains running.");
}

void WowView::closeGameWindow()
{
    if (gameWindow_ && IsWindow(gameWindow_))
    {
        PostMessageW(gameWindow_, WM_CLOSE, 0, 0);
        setStatus(L"Close requested. WoW owns its normal shutdown path.");
        gameWindow_ = nullptr;
        return;
    }
    HWND existing = nullptr;
    gameWindow_ = nullptr;
    EnumWindows(enumWindowsForExistingWoW, reinterpret_cast<LPARAM>(this));
    existing = gameWindow_;
    gameWindow_ = nullptr;
    if (existing)
    {
        PostMessageW(existing, WM_CLOSE, 0, 0);
        setStatus(L"Close requested for external WoW window.");
    }
    else
    {
        setStatus(L"No WoW window found.");
    }
}

void WowView::forgetOwnedProcess()
{
    if (processInfo_.hThread) CloseHandle(processInfo_.hThread);
    if (processInfo_.hProcess) CloseHandle(processInfo_.hProcess);
    processInfo_ = {};
    expectedPid_ = 0;
    ownsProcess_ = false;
}
#endif

} // namespace Steinberg::Vst
