local _, G = ...

-- No raw result payloads, names or provider error strings.
function G.diagnostics()
    local log = { completed = 0, sounds = 0 }
    function log:finish(sound)
        self.completed = self.completed + 1
        if sound == true then self.sounds = self.sounds + 1 end
    end
    return log
end
