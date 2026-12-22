#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#ifndef UNICODE
#define UNICODE
#endif
#define _UNICODE
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include "renderer.hpp"
#include <shellapi.h>
#include <wtsapi32.h>
#include <memory>
#include <chrono>

namespace {
constexpr wchar_t controllerClass[]=L"AmberEye.Controller.1";
constexpr wchar_t prefKey[]=L"Software\\AmberEye";
constexpr wchar_t runKey[]=L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr UINT trayMsg=WM_APP+1;
UINT shellRestart;
HWND control=nullptr,wall=nullptr;
NOTIFYICONDATAW tray{};
std::wstring executable,directory;
bool follow=true,paused=false,locked=false,rebuild=true,reset=true,hasTray=false;
int width=0,height=0;
Gaze gaze;
std::unique_ptr<Renderer> renderer;

struct Desktop { HWND host=nullptr,after=nullptr; };
BOOL CALLBACK findLayer(HWND current,LPARAM param) {
    if(FindWindowExW(current,nullptr,L"SHELLDLL_DefView",nullptr)) {
        HWND lower=FindWindowExW(nullptr,current,L"WorkerW",nullptr);
        if(lower) {
            reinterpret_cast<Desktop*>(param)->host=lower;
            return FALSE;
        }
    }
    return TRUE;
}
Desktop desktop() {
    Desktop d;
    HWND pm=FindWindowW(L"Progman",nullptr);
    if(!pm) return d;
    DWORD_PTR ignored=0;
    SendMessageTimeoutW(pm,0x052c,0xd,1,SMTO_ABORTIFHUNG,900,&ignored);
    // New Explorer layouts place the icon view and wallpaper under Progman.
    HWND icons=FindWindowExW(pm,nullptr,L"SHELLDLL_DefView",nullptr);
    if(icons && (FindWindowExW(pm,nullptr,L"WorkerW",nullptr) ||
                 (GetWindowLongPtrW(pm,GWL_EXSTYLE)&WS_EX_NOREDIRECTIONBITMAP)))
        return {pm,icons};
    EnumWindows(findLayer,reinterpret_cast<LPARAM>(&d));
    if(!d.host) {
        SendMessageTimeoutW(pm,0x052c,0,0,SMTO_ABORTIFHUNG,900,&ignored);
        EnumWindows(findLayer,reinterpret_cast<LPARAM>(&d));
    }
    return d;
}

void releaseWall() {
    renderer.reset();
    if(IsWindow(wall)) DestroyWindow(wall);
    wall=nullptr;
}
bool attach() {
    releaseWall();
    auto d=desktop();
    if(!d.host) return false;
    width=GetSystemMetrics(SM_CXSCREEN);
    height=GetSystemMetrics(SM_CYSCREEN);
    POINT origin{};
    if(!ScreenToClient(d.host,&origin) || width<=0 || height<=0) return false;
    wall=CreateWindowExW(WS_EX_NOACTIVATE|WS_EX_TRANSPARENT|WS_EX_TOOLWINDOW,
        L"AmberEye.Surface",L"Amber Eye",WS_CHILD|WS_CLIPSIBLINGS,
        origin.x,origin.y,width,height,d.host,nullptr,GetModuleHandleW(nullptr),nullptr);
    if(!wall) return false;
    if(!SetWindowPos(wall,d.after,origin.x,origin.y,width,height,SWP_NOACTIVATE|SWP_SHOWWINDOW))
        return false;
    renderer=std::make_unique<Renderer>(wall,width,height,directory,false);
    reset=true;
    return true;
}

std::wstring launchCommand() {return L"\""+executable+L"\"";}
bool startsAtLogin() {
    wchar_t value[32768]={};
    DWORD bytes=sizeof(value);
    return RegGetValueW(HKEY_CURRENT_USER,runKey,L"AmberEye",RRF_RT_REG_SZ,nullptr,value,&bytes)
        ==ERROR_SUCCESS && launchCommand()==value;
}
void menu(HWND hwnd) {
    auto m=CreatePopupMenu();
    AppendMenuW(m,MF_DISABLED|MF_GRAYED,0,L"Amber Eye  ·  龙瞳");
    AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    AppendMenuW(m,follow?MF_CHECKED:MF_STRING,1,L"瞳孔跟随鼠标");
    AppendMenuW(m,MF_STRING,2,paused?L"继续播放":L"暂停动画");
    bool startup=startsAtLogin();
    AppendMenuW(m,startup?MF_CHECKED:MF_STRING,3,L"登录时自动启动");
    AppendMenuW(m,MF_STRING,4,L"重新适配桌面");
    AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    AppendMenuW(m,MF_STRING,5,L"退出并恢复原壁纸");
    POINT p{}; GetCursorPos(&p);
    SetForegroundWindow(hwnd);
    int cmd=TrackPopupMenu(m,TPM_RIGHTBUTTON|TPM_RETURNCMD,p.x,p.y,0,hwnd,nullptr);
    PostMessageW(hwnd,WM_NULL,0,0);
    DestroyMenu(m);
    if(cmd==1) {
        follow=!follow;
        DWORD value=follow?1:0;
        RegSetKeyValueW(HKEY_CURRENT_USER,prefKey,L"Follow",REG_DWORD,&value,sizeof(value));
    } else if(cmd==2) { paused=!paused; reset=true; }
    else if(cmd==3) {
        auto data=launchCommand();
        auto code=startup?RegDeleteKeyValueW(HKEY_CURRENT_USER,runKey,L"AmberEye"):
            RegSetKeyValueW(HKEY_CURRENT_USER,runKey,L"AmberEye",REG_SZ,data.c_str(),DWORD((data.size()+1)*sizeof(wchar_t)));
        if(code!=ERROR_SUCCESS) MessageBoxW(hwnd,L"无法更改登录启动设置。",L"Amber Eye",MB_ICONWARNING);
    } else if(cmd==4) rebuild=true;
    else if(cmd==5) PostMessageW(hwnd,WM_CLOSE,0,0);
}
LRESULT CALLBACK controller(HWND hwnd,UINT msg,WPARAM wp,LPARAM lp) {
    if(msg==shellRestart && shellRestart) { hasTray=false; rebuild=true; return 0; }
    switch(msg) {
        case trayMsg:
            if(lp==WM_RBUTTONUP || lp==WM_LBUTTONUP) menu(hwnd);
            return 0;
        case WM_DISPLAYCHANGE: rebuild=true; return 0;
        case WM_WTSSESSION_CHANGE:
            if(wp==WTS_SESSION_LOCK) locked=true;
            if(wp==WTS_SESSION_UNLOCK) {locked=false; reset=true;}
            return 0;
        case WM_POWERBROADCAST:
            if(wp==PBT_APMRESUMEAUTOMATIC) rebuild=true;
            return TRUE;
        case WM_CLOSE: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(hwnd,msg,wp,lp);
}
LRESULT CALLBACK surface(HWND hwnd,UINT msg,WPARAM wp,LPARAM lp) {
    if(msg==WM_NCHITTEST) return HTTRANSPARENT;
    if(msg==WM_ERASEBKGND) return 1;
    return DefWindowProcW(hwnd,msg,wp,lp);
}
bool covered() {
    HWND front=GetForegroundWindow();
    if(!front || front==control || front==GetShellWindow() || front==GetParent(wall)) return false;
    wchar_t cls[128]{};
    GetClassNameW(front,cls,128);
    if(!wcscmp(cls,L"WorkerW") || !wcscmp(cls,L"Progman")) return false;
    RECT r{},work{};
    return GetWindowRect(front,&r) && SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0)
        && r.left<=work.left && r.top<=work.top && r.right>=work.right && r.bottom>=work.bottom;
}
void run(HINSTANCE instance) {
    shellRestart=RegisterWindowMessageW(L"TaskbarCreated");
    WTSRegisterSessionNotification(control,NOTIFY_FOR_THIS_SESSION);
    DWORD value=1,bytes=sizeof(value);
    if(RegGetValueW(HKEY_CURRENT_USER,prefKey,L"Follow",RRF_RT_REG_DWORD,nullptr,&value,&bytes)==ERROR_SUCCESS)
        follow=value!=0;
    tray.cbSize=sizeof(tray); tray.hWnd=control; tray.uID=1;
    tray.uFlags=NIF_ICON|NIF_MESSAGE|NIF_TIP; tray.uCallbackMessage=trayMsg;
    tray.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(101));
    if(!tray.hIcon) tray.hIcon=LoadIconW(nullptr,IDI_APPLICATION);
    lstrcpynW(tray.szTip,L"Amber Eye · 龙瞳",128);
    using Clock=std::chrono::steady_clock;
    auto start=Clock::now();
    double last=0,next=0,t=0;
    int attempts=0;
    while(true) {
        MSG msg;
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)) {
            if(msg.message==WM_QUIT) return;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        double now=std::chrono::duration<double>(Clock::now()-start).count();
        if(now>=next) {
            next=now+.35;
            if(!hasTray) hasTray=Shell_NotifyIconW(NIM_ADD,&tray)!=FALSE;
            if(!locked && (rebuild || !IsWindow(wall) || !hasTray)) {
                if(!hasTray || !attach()) {
                    if(++attempts>30) throw std::runtime_error("Cannot attach to Windows Explorer. Restart Explorer and try again.");
                    continue;
                }
                attempts=0; rebuild=false;
            }
            if(paused || locked || covered()) reset=true;
            else {
                float dt=reset?.016f:float(std::clamp(now-last,.00001,.085));
                if(reset) {gaze={}; reset=false;}
                last=now;
                t=std::fmod(t+dt,24.);
                POINT p{};
                if(follow) GetCursorPos(&p);
                int fps=gaze.sample(p.x,p.y,width,height,follow,now,dt);
                renderer->draw(float(t),gaze);
                next=now+1./fps;
            }
        }
        double left=next-std::chrono::duration<double>(Clock::now()-start).count();
        MsgWaitForMultipleObjectsEx(0,nullptr,DWORD(std::max(0.,std::ceil(1000.*left))),QS_ALLINPUT,MWMO_INPUTAVAILABLE);
    }
}
}

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR args,int) {
    bool test=wcscmp(args,L"--self-test")==0;
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    wchar_t module[32768]={};
    GetModuleFileNameW(nullptr,module,32768);
    executable=module;
    directory=executable.substr(0,executable.find_last_of(L"\\")+1);
    if(!test && FindWindowW(controllerClass,nullptr)) return 0;
    if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED))) return 1;
    int result=0;
    try {
        WNDCLASSW wc={};
        wc.hInstance=instance; wc.lpfnWndProc=surface; wc.lpszClassName=L"AmberEye.Surface";
        RegisterClassW(&wc);
        wc.lpfnWndProc=controller; wc.lpszClassName=controllerClass;
        RegisterClassW(&wc);
        control=CreateWindowExW(WS_EX_TOOLWINDOW,controllerClass,L"Amber Eye",WS_POPUP,
            0,0,824,471,nullptr,nullptr,instance,nullptr);
        if(!control) throw std::runtime_error("Cannot create window");
        if(test) {
            Renderer r(control,824,471,directory,true);
            int left=r.slit(-.20f),center=r.slit(0),right=r.slit(.20f);
            if(center-left<40 || right-center<40 || std::abs(center-412)>8)
                throw std::runtime_error("Eye position test failed");
        } else run(instance);
    } catch(const std::exception& e) {
        if(test) {
            FILE* out=_wfopen((directory+L"test-error.txt").c_str(),L"wb");
            if(out) {std::fputs(e.what(),out); std::fclose(out);}
        } else MessageBoxA(nullptr,e.what(),"Amber Eye",MB_ICONERROR);
        result=1;
    }
    if(hasTray) Shell_NotifyIconW(NIM_DELETE,&tray);
    releaseWall();
    if(control) { WTSUnRegisterSessionNotification(control); DestroyWindow(control); }
    CoUninitialize();
    return result;
}
