Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
userProfile = WshShell.ExpandEnvironmentStrings("%USERPROFILE%")
uvPath = userProfile & "\.local\bin\uv.exe"
If fso.FileExists(uvPath) Then
    cmd = "cmd.exe /c cd /d """ & scriptDir & """ && """ & uvPath & """ run --with av --with imageio-ffmpeg --with edge-tts python start_remuxer.py"
Else
    cmd = "cmd.exe /c cd /d """ & scriptDir & """ && python start_remuxer.py"
End If
WshShell.Run cmd, 0, False
