Option Explicit

Dim wmi, procs, proc, alreadyRunning
alreadyRunning = False
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
Set procs = wmi.ExecQuery("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name LIKE 'python%.exe'")
For Each proc In procs
  If Not IsNull(proc.CommandLine) Then
    If InStr(1, proc.CommandLine, "usb_print_server.py", 1) > 0 Then
      alreadyRunning = True
      Exit For
    End If
  End If
Next

If Not alreadyRunning Then
  Dim shell, pyExe, scriptPath
  Set shell = CreateObject("WScript.Shell")
  pyExe = "C:\msys64\mingw64\bin\pythonw.exe"
  scriptPath = "C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app\web_preview\usb_print_server.py"
  shell.CurrentDirectory = "C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app\web_preview"
  shell.Run """" & pyExe & """ -u """ & scriptPath & """", 0, False
End If
