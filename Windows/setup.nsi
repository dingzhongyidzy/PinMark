Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
Name "PinMark"
OutFile "artifacts\PinMark-0.6.2-Windows-x64-Setup.exe"
InstallDir "$LOCALAPPDATA\Programs\PinMark"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 32
!define MUI_ICON "PinMark\PinMark.ico"
!define MUI_UNICON "PinMark\PinMark.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\PinMark.exe"
!define UNKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\PinMark"
VIProductVersion "0.6.2.0"
VIAddVersionKey "FileDescription" "PinMark for Windows Setup"
VIAddVersionKey "ProductName" "PinMark"
VIAddVersionKey "FileVersion" "0.6.2"
VIAddVersionKey "LegalCopyright" "PinMark contributors, based on Tendedero by Alejandro Buján"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"

LangString InUse 1033 "Please quit PinMark from the system tray first."
LangString InUse 2052 "请先在任务栏托盘中退出 PinMark，再重新运行安装程序。"
LangString NeedsWindows 1033 "64-bit Windows 10 version 2004 or newer is required."
LangString NeedsWindows 2052 "需要 64 位 Windows 10 版本 2004 或更新版本。"

!macro CheckOpen
 System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "Local\PinMark.Windows.Single") p.r0'
 StrCmp $0 0 +4
 System::Call 'kernel32::CloseHandle(p r0)'
 MessageBox MB_OK|MB_ICONEXCLAMATION "$(InUse)" /SD IDOK
 Abort
!macroend

Function .onInit
 ${IfNot} ${RunningX64}
 ${OrIfNot} ${AtLeastWin10}
 ${OrIfNot} ${AtLeastBuild} 19041
   MessageBox MB_OK|MB_ICONEXCLAMATION "$(NeedsWindows)" /SD IDOK
   Abort
 ${EndIf}
 !insertmacro CheckOpen
FunctionEnd

Function un.onInit
 !insertmacro CheckOpen
FunctionEnd

Section "PinMark"
 SetShellVarContext current
 SetOutPath "$INSTDIR"
 SetOverwrite on
 File /r "artifacts\app\*"
 WriteUninstaller "$INSTDIR\Uninstall.exe"
 CreateShortcut "$SMPROGRAMS\PinMark.lnk" "$INSTDIR\PinMark.exe"
 WriteRegStr HKCU "${UNKEY}" "DisplayName" "PinMark"
 WriteRegStr HKCU "${UNKEY}" "Publisher" "PinMark"
 WriteRegStr HKCU "${UNKEY}" "DisplayVersion" "0.6.2"
 WriteRegStr HKCU "${UNKEY}" "DisplayIcon" "$INSTDIR\PinMark.exe"
 WriteRegStr HKCU "${UNKEY}" "InstallLocation" "$INSTDIR"
 WriteRegStr HKCU "${UNKEY}" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
 WriteRegDWORD HKCU "${UNKEY}" "NoModify" 1
 WriteRegDWORD HKCU "${UNKEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
 SetShellVarContext current
 Delete "$SMPROGRAMS\PinMark.lnk"
 ReadRegStr $1 HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "PinMark"
 StrCmp $1 '$\"$INSTDIR\PinMark.exe$\"' 0 +2
 DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "PinMark"
 DeleteRegKey HKCU "${UNKEY}"
 !include "artifacts\uninstall-files.nsh"
 Delete "$INSTDIR\Uninstall.exe"
 RMDir "$INSTDIR"
SectionEnd
