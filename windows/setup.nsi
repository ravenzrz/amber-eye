Unicode true
ManifestDPIAware true
RequestExecutionLevel user
SetCompressor /SOLID lzma
Name "Amber Eye · 龙瞳"
OutFile "..\dist\AmberEye-Windows-x64-Setup.exe"
InstallDir "$LOCALAPPDATA\Programs\AmberEye"
Icon "Amber.ico"
UninstallIcon "Amber.ico"
ShowInstDetails nevershow
!include "MUI2.nsh"
!include "x64.nsh"
!define MUI_ICON "Amber.ico"
!define MUI_UNICON "Amber.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\AmberEye.exe"
!define MUI_FINISHPAGE_RUN_TEXT "立即启动并应用到主屏幕"
!define MUI_WELCOMEPAGE_TITLE "安装 Amber Eye · 龙瞳"
!define MUI_WELCOMEPAGE_TEXT "安装后，龙瞳将跟随鼠标，静止一秒后自动回正。$\r$\n$\r$\n仅为当前用户安装。可以通过系统托盘的龙瞳图标暂停、选择登录时自动启动或退出恢复原壁纸。"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!define ARP "Software\Microsoft\Windows\CurrentVersion\Uninstall\AmberEye"

!macro StopEye
    FindWindow $0 "AmberEye.Controller.1"
    StrCmp $0 0 stopped
    SendMessage $0 0x0010 0 0 /TIMEOUT=1500
    Sleep 800
    FindWindow $0 "AmberEye.Controller.1"
    StrCmp $0 0 stopped
    MessageBox MB_OK|MB_ICONEXCLAMATION "请先从托盘退出 Amber Eye。" /SD IDOK
    Abort
    stopped:
!macroend

Function .onInit
    ${IfNot} ${RunningX64}
        MessageBox MB_ICONSTOP "需要 64 位 Windows。"
        Abort
    ${EndIf}
FunctionEnd

Section "Amber Eye"
    !insertmacro StopEye
    SetOutPath "$INSTDIR"
    File "..\build\AmberEye.exe"
    File "..\build\eye.hlsl"
    File "..\assets\eye.png"
    File "..\assets\clear.png"
    File "..\assets\moor.png"
    File "..\assets\shut.png"
    File "..\LICENSE"
    WriteUninstaller "$INSTDIR\Uninstall.exe"
    CreateShortcut "$SMPROGRAMS\Amber Eye.lnk" "$INSTDIR\AmberEye.exe"
    WriteRegStr HKCU "${ARP}" "DisplayName" "Amber Eye · 龙瞳"
    WriteRegStr HKCU "${ARP}" "DisplayVersion" "1.0.0"
    WriteRegStr HKCU "${ARP}" "DisplayIcon" "$INSTDIR\AmberEye.exe"
    WriteRegStr HKCU "${ARP}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
    WriteRegDWORD HKCU "${ARP}" "NoModify" 1
    WriteRegDWORD HKCU "${ARP}" "NoRepair" 1
SectionEnd

Section "Uninstall"
    !insertmacro StopEye
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "AmberEye"
    DeleteRegKey HKCU "Software\AmberEye"
    DeleteRegKey HKCU "${ARP}"
    Delete "$SMPROGRAMS\Amber Eye.lnk"
    Delete "$INSTDIR\AmberEye.exe"
    Delete "$INSTDIR\eye.hlsl"
    Delete "$INSTDIR\eye.png"
    Delete "$INSTDIR\clear.png"
    Delete "$INSTDIR\moor.png"
    Delete "$INSTDIR\shut.png"
    Delete "$INSTDIR\LICENSE"
    Delete "$INSTDIR\Uninstall.exe"
    RMDir "$INSTDIR"
SectionEnd
