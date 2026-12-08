Option Explicit
' Lanza el watchdog de RestoAdmin sin mostrar la consola.
' La tarea programada llama a este VBS en vez de a pwsh.exe directamente.
Dim shell, command, extra
extra = ""
If WScript.Arguments.Count > 0 Then extra = " " & WScript.Arguments(0)

command = """C:\Users\Rafa\AppData\Local\Microsoft\WindowsApps\Microsoft.PowerShell_8wekyb3d8bbwe\pwsh.exe"" -NoProfile -ExecutionPolicy Bypass -File ""D:\Proyecto de Tesis\RestoAdmin\scripts\watchdog.ps1""" & extra

Set shell = CreateObject("WScript.Shell")
' 0 = ventana oculta; False = no esperar a que termine.
shell.Run command, 0, False
