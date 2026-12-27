Option Explicit

Dim filesystem, shell, folder, powershell, companion, win64, game, processes
Set filesystem = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")
folder = filesystem.GetParentFolderName(WScript.ScriptFullName)
powershell = shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"
companion = folder & "\start-pairing.ps1"
win64 = filesystem.GetAbsolutePathName(folder & "\..\..\..\..")
If filesystem.FileExists(companion) Then
    Set processes = GetObject("winmgmts:\\.\root\cimv2").ExecQuery( _
        "SELECT ProcessId, ExecutablePath FROM Win32_Process WHERE Name = 'swords-Win64-Shipping.exe'")
    For Each game In processes
        If StrComp(game.ExecutablePath, win64 & "\swords-Win64-Shipping.exe", vbTextCompare) = 0 Then
            shell.Run """" & powershell & """ -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned" & _
                " -File """ & companion & """ -GameId " & CLng(game.ProcessId), 0, False
            Exit For
        End If
    Next
End If
