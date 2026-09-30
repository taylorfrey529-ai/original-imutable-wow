#pragma once

#include "public.sdk/source/common/pluginview.h"

#ifdef _WIN32
#include <windows.h>
#include <string>
#endif

namespace Steinberg::Vst {

class WowView final : public CPluginView
{
public:
    WowView();
    ~WowView() override;

    tresult PLUGIN_API isPlatformTypeSupported(FIDString type) override;
    tresult PLUGIN_API attached(void* parent, FIDString type) override;
    tresult PLUGIN_API removed() override;
    tresult PLUGIN_API onSize(ViewRect* newSize) override;
    tresult PLUGIN_API canResize() override { return kResultTrue; }
    tresult PLUGIN_API checkSizeConstraint(ViewRect* rect) override;

private:
#ifdef _WIN32
    enum : int { kLaunchButton = 1001, kDetachButton = 1002, kCloseButton = 1003, kPollTimer = 42 };

    static LRESULT CALLBACK windowProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam);
    static BOOL CALLBACK enumWindowsForProcess(HWND hwnd, LPARAM lParam);
    static BOOL CALLBACK enumWindowsForExistingWoW(HWND hwnd, LPARAM lParam);

    bool createNativeView(HWND parent);
    void destroyNativeView();
    void layout();
    void setStatus(const std::wstring& text);
    std::wstring resolveWowExe() const;
    std::wstring resolveWowArgs() const;
    std::wstring readRegistryString(const wchar_t* name) const;
    void launchOrAttach();
    void pollForWindow();
    void attachExistingWindow(HWND candidate, bool ownedProcess);
    void detachGameWindow();
    void closeGameWindow();
    void forgetOwnedProcess();
    static bool isLikelyWowWindow(HWND hwnd);

    HWND nativeWindow_ {nullptr};
    HWND launchButton_ {nullptr};
    HWND detachButton_ {nullptr};
    HWND closeButton_ {nullptr};
    HWND statusLabel_ {nullptr};
    HWND gameWindow_ {nullptr};
    HWND originalParent_ {nullptr};
    LONG_PTR originalStyle_ {0};
    LONG_PTR originalExStyle_ {0};
    PROCESS_INFORMATION processInfo_ {};
    DWORD expectedPid_ {0};
    bool ownsProcess_ {false};
#endif
};

} // namespace Steinberg::Vst
