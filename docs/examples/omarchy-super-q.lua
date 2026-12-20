-- Optional Hyprland Lua binding. Load only after Omarchy's default bindings.
-- Supply the exact window class reported for Micro-Pandora on this desktop.
return function(player_class)
    assert(type(player_class) == "string" and player_class ~= "", "Micro-Pandora window class is required")
    local combo = "SUPER + Q"
    hl.unbind(combo)
    hl.bind(combo, function()
        local window = hl.get_active_window()
        if not window then
            return
        end
        if window.class == player_class and window.title == "Micro-Pandora" then
            -- Use the app's graceful quit action, not a signal or a window close.
            hl.dispatch(hl.dsp.send_shortcut({mods = "CTRL SHIFT", key = "Q"}))
        else
            -- Stock Omarchy Super-Q behavior. Super-W remains untouched.
            hl.dispatch(hl.dsp.window.close())
        end
    end, {description = "Quit Micro-Pandora, otherwise close window"})
end
