-- Run from the repository root: lua tests/omarchy-super-q.lua
local active, combo, action
local dispatched = {}
hl = {
    unbind = function(key) assert(key == "SUPER + Q") end,
    bind = function(key, task)
        assert(not combo)
        combo, action = key, task
    end,
    get_active_window = function() return active end,
    dispatch = function(request) dispatched[#dispatched + 1] = request end,
    dsp = {
        send_shortcut = function(arg)
            assert(arg.mods == "CTRL SHIFT" and arg.key == "Q")
            return "quit"
        end,
        window = {close = function() return "close" end},
    },
}

local configure = dofile("docs/examples/omarchy-super-q.lua")
local ok = pcall(configure, "")
assert(not ok and not combo)
configure("verified-app-class")
assert(combo == "SUPER + Q")

active = {class = "verified-app-class", title = "Micro-Pandora"}
action()
assert(dispatched[1] == "quit")

active = {class = "a-browser", title = "Micro-Pandora"}
action()
assert(dispatched[2] == "close")

active = {class = "verified-app-class", title = "Another shell window"}
action()
assert(dispatched[3] == "close")

active = nil
action()
assert(#dispatched == 3)
print("Super-Q routes only the verified Micro-Pandora window to Quit; stock close is preserved")
