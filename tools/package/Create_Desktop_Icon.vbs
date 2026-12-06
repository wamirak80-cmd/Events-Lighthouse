' Creates a desktop shortcut to Events_Lighthouse.exe in this folder.
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)
exe = here & "\Events_Lighthouse.exe"
Set lnk = sh.CreateShortcut(sh.SpecialFolders("Desktop") & "\Events Lighthouse.lnk")
lnk.TargetPath = exe
lnk.WorkingDirectory = here
lnk.IconLocation = exe & ",0"
lnk.Description = "Events Lighthouse - International Cooperation Directorate"
lnk.Save
MsgBox "Desktop icon created.", 64, "Events Lighthouse"
