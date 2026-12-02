-- Append to your existing Hammerspoon configuration; do not replace it.
hs.loadSpoon("Mend")
spoon.Mend:configure({
    rightFraction = 0.05,
    showClock = true,
    clockStyle = "pixel",
    clockFormat = "%H:%M",
    hotkey = { { "ctrl", "alt", "cmd" }, "B" },
    restartRectangle = true,
}):start()
-- Select your own display in Mend's menu on first launch.
