-- Load after the Omarchy defaults. Scope Quit to the verified player window;
-- all other normal windows retain stock Super+Q and Super+W is untouched.
return function(plugin_class)
    assert(type(plugin_class) == "string" and plugin_class ~= "", "Exact Omarchy player class required")
    local desktop_class = "io.github.micro23.MicroPandora"
    local combo = "SUPER + Q"
    hl.unbind(combo)
    hl.bind(combo, function()
        local window = hl.get_active_window()
        if not window then return end
        if window.class == plugin_class and window.title == "Micro-Pandora" then
            -- Quit the plugin's playback session, never the Quickshell host.
            hl.dispatch(hl.dsp.exec_cmd(
                "omarchy-shell io.github.micro23.micro-pandora.player quitPlayer"))
        elseif window.class == desktop_class and window.title == "Micro-Pandora" then
            -- Match Omarchy's down/up approach for focused Qt shortcuts. Physically
            -- held Super is not folded into the synthetic Ctrl+Shift+Q.
            hl.dispatch(hl.dsp.send_key_state({mods = "CTRL SHIFT", key = "Q", state = "down"}))
            hl.timer(function()
                hl.dispatch(hl.dsp.send_key_state({mods = "CTRL SHIFT", key = "Q", state = "up"}))
            end, {timeout = 50, type = "oneshot"})
        else
            hl.dispatch(hl.dsp.window.close())
        end
    end, {description = "Quit Micro-Pandora, otherwise close window"})
end
