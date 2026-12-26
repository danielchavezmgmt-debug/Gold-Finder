local _, G = ...
function G.session()
    local session = { state = "CLOSED", generation = 0 }
    function session:change(state)
        if state ~= "OPEN" and state ~= "CLOSED" then state = "UNAVAILABLE" end
        self.generation = self.generation + 1
        self.state = state
        if self.invalidate then self.invalidate() end
    end
    return session
end
