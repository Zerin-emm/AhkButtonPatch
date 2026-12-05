#Requires AutoHotkey v2.0
#SingleInstance Force
#NoTrayIcon

; Fixed layout for pixel-verification. Coordinates are physical pixels
; (-DPIScale) so the captured bitmap is reproducible across runs.
g := Gui("-DPIScale", "AHK-PATCH-VERIFY")
g.BackColor := "White"
g.Add("Button", "x20 y20 w120 h32", "浏览...")
g.Add("Text", "x20 y70 w240 h20", "白底按钮回归验证")
g.Show("x100 y100 w300 h150")
SetTimer(() => ExitApp(), -6000)
