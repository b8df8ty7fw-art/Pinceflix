Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
userProfile = WshShell.ExpandEnvironmentStrings("%USERPROFILE%")
pyPath = userProfile & "\.local\bin\python3.12.exe"
If fso.FileExists(pyPath) Then
    cmd = """" & pyPath & """ """ & scriptDir & "\auto_gateway_daemon.py"""
Else
    cmd = "python """ & scriptDir & "\auto_gateway_daemon.py"""
End If
WshShell.Run cmd, 0, False
