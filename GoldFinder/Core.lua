local _, G = ...
function G.new(saved, ports)
    local prefs, warning = G.config.load(saved)
    local app = { prefs = prefs, warning = warning, log = G.diagnostics() }
    local gold = ports and ports.gold
    local listings = ports and ports.listings

    function app:beginGame()
        self.override=nil
        if self.session then
            self.session:change("CLOSED")
        else
            self.session = G.session()
            self.scan = G.scan(self.session, listings, self.log, self.prefs, self, ports)
        end
        local balance
        if not G.providers.block(gold, "gold") then balance = gold:balance() end
        self.budget, self.budgetError = G.config.budget(balance)
    end
    function app:setBudget(amount)
        local nextBudget, reason = G.config.budget(self.budget and self.budget.available, amount)
        if not nextBudget then return nil, reason end
        if self.scan.model and G.providers.block(listings,"listings") then
            return nil,"NOT_READY"
        end
        self.override=amount
        self.budget = nextBudget
        if self.scan.model then return true,self.scan:recalculate(true) end
        return true
    end
    function app:vendorResults()
        if self.scan.model then return nil,"USE_MODEL" end
        if self.scan.state ~= "COMPLETE" then return nil, "NO_BATCH" end
        return G.vendor.evaluate(self.scan.results, ports, self.budget, self.prefs)
    end
    function app:opportunities(funded)
        if self.scan.model then return self.scan.model end
        if self.scan.state ~= "COMPLETE" then return nil, "NO_BATCH" end
        return G.compare(self.scan.results, ports, funded and self.budget and G.config.budget(self.budget.available,self.budget.funded) or self.budget, self.prefs, ports and ports.context)
    end
    function app:allocations()
        if self.scan.model then return self.scan.model.plans end
        if self.scan.state~="COMPLETE" then return nil,"NO_BATCH" end
        local rows,gen=self.scan.results,self.session.generation
        return G.allocate({rows=rows,ports=ports,budget=self.budget,prefs=self.prefs,cancelled=function()
            return self.session.generation~=gen or self.scan.state~="COMPLETE" or rows~=self.scan.results
        end})
    end
    -- The host supplies an opaque character slot and UTC seconds.
    -- Never bind game globals or overwrite a rejected snapshot here.
    function app:openLedger(scope,snapshot,now)
        if self.preview or self.ledger or type(now)~="function" then return nil,"CONTEXT" end
        local book,why=G.ledger.open(scope,snapshot)
        if not book then return nil,why end
        book.owner=self.scan
        self.ledger,self.now=book,now
        return book
    end
    function app:preferences()
        if self.warning == "SCHEMA" then return nil, self.warning end
        return G.config.load(self.prefs)
    end
    app:beginGame()
    return app
end

-- Bootstrap owns the character application after ADDON_LOADED.
G.instance = G.new()
