; one file, no questions: unpacks next to the user's other apps and opens the window
Unicode true
!include "LogicLib.nsh"
!include "x64.nsh"
Name "Noonix TV Installer"
OutFile "${OUT}"
Icon "${SRC}/icon.ico"
RequestExecutionLevel user
SilentInstall silent
SetCompressor /SOLID lzma
InstallDir "$LOCALAPPDATA\Noonix TV Installer"
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "Noonix TV Installer"
VIAddVersionKey "FileDescription" "Noonix TV Installer"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "GPL-3.0-or-later"

Section
  ${IfNot} ${RunningX64}
    MessageBox MB_OK "This needs a 64-bit Windows 10 or newer."
    Quit
  ${EndIf}
  SetOutPath "$INSTDIR"
  File /r "${SRC}/app"
  ${If} ${Errors}
    ClearErrors
  ${EndIf}
  Exec '"$INSTDIR\app\python\pythonw.exe" "$INSTDIR\app\installer.pyz"'
SectionEnd
