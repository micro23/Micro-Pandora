-- Run from the repository root: lua tests/omarchy-super-q.lua
local active, combo, action, release
local dispatched = {}
hl = {
    unbind = function(key) assert(key == "SUPER + Q") end,
    bind = function(key, task)
        assert(not combo)
        combo, action = key, task
    end,
    get_active_window = function() return active end,
    dispatch = function(request) dispatched[#dispatched + 1] = request end,
    timer = function(fn, opts)
        assert(opts.type == "oneshot" and opts.timeout == 50)
        release = fn
    end,
    dsp = {
        exec_cmd = function(command)
            assert(command == "omarchy-shell io.github.micro23.micro-pandora.player quitPlayer")
            return "quit plugin"
        end,
        send_key_state = function(arg)
            assert(arg.mods == "CTRL SHIFT" and arg.key == "Q")
            return arg.state
        end,
        window = {close = function() return "close" end},
    },
}

local configure = dofile("docs/examples/omarchy-super-q.lua")
local ok = pcall(configure, "")
assert(not ok and not combo)
configure("verified-plugin-class")
assert(combo == "SUPER + Q")

active = {class = "verified-plugin-class", title = "Micro-Pandora"}
action()
assert(dispatched[1] == "quit plugin")

active = {class = "other-app", title = "Micro-Pandora"}
action()
assert(dispatched[2] == "close")

active = {class = "verified-plugin-class", title = "Another shell window"}
action()
assert(dispatched[3] == "close")

active = {class = "io.github.micro23.MicroPandora", title = "Micro-Pandora"}
action()
release()
assert(dispatched[4] == "down" and dispatched[5] == "up")

active = nil
action()
assert(#dispatched == 5)
print("Super-Q quits the focused plugin or standalone app and preserves stock close elsewhere")
