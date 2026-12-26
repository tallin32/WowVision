local G = WowVision.genericWindow
local function rect(x, y, w, h)
    return { left = x or 10, top = y or 100, width = w or 80, height = h or 20 }
end
local function frame(key, role, children)
    return {
        key = key,
        role = role or "button",
        children = children or {},
        rect = rect(),
        visible = true,
        enabled = true,
    }
end
local function fixture()
    local first, second = frame("spell:1"), frame("spell:2")
    first.caption, second.caption = "Duplicate private caption", "Duplicate private caption"
    second.enabled, second.rect = false, nil
    local edit = frame("edit", "edit")
    edit.value = "PRIVATE_TYPED_VALUE"
    local hidden = frame("hidden", "group", { frame("hidden-child") })
    hidden.visible = false
    local group = frame("group", "group", { first, second, edit, frame(nil), hidden })
    return frame("root", "window", { group }), first, second, edit, hidden
end
local function reader()
    local R = { calls = {}, total = 0, sideEffects = 0 }
    local function record(self, f, op)
        self.total = self.total + 1
        self.calls[f] = self.calls[f] or {}
        self.calls[f][op] = (self.calls[f][op] or 0) + 1
        if f.forbidden and op ~= "allowed" then
            error("PRIVATE_FORBIDDEN_DESCENDANT")
        end
        if f.trap then
            error("PRIVATE_FORBIDDEN_CHILD")
        end
    end
    function R:allowed(f)
        record(self, f, "allowed")
        return not f.forbidden
    end
    function R:visible(f)
        record(self, f, "visible")
        return f.visible
    end
    function R:identity(f)
        record(self, f, "identity")
        return f.key
    end
    function R:role(f)
        record(self, f, "role")
        return f.role
    end
    function R:bounds(f)
        record(self, f, "bounds")
        return f.rect
    end
    function R:enabled(f)
        record(self, f, "enabled")
        return f.enabled
    end
    function R:checked(f)
        record(self, f, "checked")
        return f.checked
    end
    function R:staticLabel(f)
        record(self, f, "staticLabel")
        return f.label
    end
    function R:children(f)
        record(self, f, "children")
        return f.children
    end
    for _, name in ipairs({ "text", "editValue", "action", "focus", "bind" }) do
        R[name] = function()
            R.sideEffects = R.sideEffects + 1
            error("PRIVATE_SIDE_EFFECT")
        end
    end
    return R
end
local function equal(t, a, b)
    t:assertEqual(type(a), type(b))
    if type(a) ~= "table" then
        t:assertEqual(a, b)
        return
    end
    for k, v in pairs(a) do
        equal(t, v, b[k])
    end
    for k in pairs(b) do
        t:assertNotNil(a[k])
    end
end
local function strings(t, value)
    if type(value) == "string" then
        t:assertFalse(value:find("PRIVATE", 1, true))
        t:assertFalse(value:find("private", 1, true))
        t:assertFalse(value:find("Duplicate", 1, true))
    elseif type(value) == "table" then
        t:assertNil(getmetatable(value))
        for k, v in pairs(value) do
            strings(t, k)
            strings(t, v)
        end
    else
        t:assertTrue(type(value) == "boolean" or type(value) == "number")
    end
end
local function diagnostic(root, R)
    local lines, dump = {}, { unrelated = { "keep" } }
    local D = G.newDiagnostics(
        function()
            return root()
        end,
        R or reader(),
        function(text, ...)
            lines[#lines + 1] = string.format(text, ...)
        end,
        function()
            return dump
        end,
        function(v)
            dump = v
        end
    )
    return D, lines, function()
        return dump
    end
end
WowVision.testing.testRunner:addSuite("GenericWindowInspection", {
    ["nested synthetic fixture has exact sanitized structure"] = function(t)
        local root = fixture()
        local s = G.newInspector(reader()):capture(root, "fixture")
        local expected = {
            schema = 1,
            client = "retail",
            root = "fixture",
            generation = 1,
            complete = false,
            nodes = {},
            omissions = { { reason = "geometry", at = "fixture/n2" }, { reason = "hidden", at = "fixture/n2" } },
        }
        for i, role in ipairs({ "window", "group", "button", "button", "edit", "button" }) do
            local n = {
                id = i == 1 and "fixture" or "fixture/n" .. i,
                order = i <= 2 and 1 or i - 2,
                role = role,
                name = "label-" .. i,
                nameSource = "redacted",
                geometry = i == 4 and "unknown" or "known",
                visible = "yes",
                enabled = i == 4 and "no" or "yes",
                checked = "unknown",
                action = "inspect",
                transient = i == 6,
            }
            if i > 1 then
                n.parent = i == 2 and "fixture" or "fixture/n2"
            end
            if i ~= 4 then
                n.rect = { left = 0, top = 0, width = 80, height = 20 }
            end
            expected.nodes[i] = n
        end
        equal(t, s, expected)
        t:assertTrue(G.validate(s))
    end,
    ["equivalent captures keep IDs and recycled semantic rows change IDs"] = function(t)
        local root, row = fixture()
        local I = G.newInspector(reader())
        local a = I:capture(root, "fixture")
        local other = fixture()
        local b = I:capture(other, "fixture")
        for i = 1, 5 do
            t:assertEqual(a.nodes[i].id, b.nodes[i].id)
        end
        t:assertTrue(a.nodes[6].transient)
        t:assertNotEqual(a.nodes[6].id, b.nodes[6].id)
        row.key = "spell:999"
        local c = I:capture(root, "fixture")
        t:assertNotEqual(a.nodes[3].id, c.nodes[3].id)
        row.caption = "a changed caption"
        t:assertEqual(c.nodes[3].id, I:capture(root, "fixture").nodes[3].id)
    end,
    ["forbidden and hidden subtrees are pruned before property reads"] = function(t)
        local forbidden = frame("PRIVATE_FRAME_NAME", "group", { { trap = true } })
        forbidden.forbidden = true
        local hidden = frame("hidden", "group", { { trap = true } })
        hidden.visible = false
        local root = frame("root", "window", { forbidden, hidden })
        local R = reader()
        local s = G.newInspector(R):capture(root, "fixture")
        t:assertEqual(#s.nodes, 1)
        equal(t, R.calls[forbidden], { allowed = 1 })
        equal(t, R.calls[hidden], { allowed = 1, visible = 1 })
        t:assertNil(R.calls[forbidden.children[1]])
        t:assertNil(R.calls[hidden.children[1]])
        t:assertEqual(s.omissions[1].reason, "forbidden")
    end,
    ["private strings and error payloads never enter snapshots or diagnostics"] = function(t)
        local root, row = fixture()
        root.key, row.key = "PRIVATE_ROOT_NAME", "PRIVATE_ROW_NAME"
        local R = reader()
        R.bounds = function()
            error("PRIVATE_API_ERROR")
        end
        R.staticLabel = function()
            return "PRIVATE_CHAT_MAIL_ACCOUNT_TOOLTIP"
        end
        local s = G.newInspector(R):capture(root, "fixture")
        t:assertEqual(R.sideEffects, 0)
        strings(t, s)
        local D, lines, dump = diagnostic(function()
            return root
        end, R)
        D:run("inspect")
        D:run("export")
        D:run("status")
        strings(t, dump().genericWindow)
        for _, line in ipairs(lines) do
            strings(t, line)
        end
        local bad, why = G.sanitize({ PRIVATE = "PRIVATE_ERROR" })
        t:assertNil(bad)
        t:assertEqual(why, "invalid snapshot")
    end,
    ["geometry uses root upper left with downward Y and preserves unknowns"] = function(t)
        local child = frame("child")
        local root = frame("root", "window", { child })
        root.rect, child.rect = rect(100, 400, 600, 300), rect(120, 360, 30, 10)
        local s = G.newInspector(reader()):capture(root, "fixture")
        equal(t, s.nodes[2].rect, { left = 20, top = 40, width = 30, height = 10 })
        child.rect = nil
        t:assertEqual(G.newInspector(reader()):capture(root, "fixture").nodes[2].geometry, "unknown")
    end,
    ["cyclic frames and duplicate identities terminate with explicit omissions"] = function(t)
        local root = frame("root", "window")
        root.children = { root, frame("duplicate"), frame("duplicate") }
        local s = G.newInspector(reader()):capture(root, "fixture")
        t:assertEqual(#s.nodes, 2)
        t:assertEqual(s.omissions[1].reason, "cycle")
        t:assertEqual(s.omissions[2].reason, "identity")
        t:assertFalse(s.complete)
    end,
    ["oversized and deep trees terminate within fixed budgets"] = function(t)
        local root = frame("root", "window")
        for i = 1, 20 do
            local group = frame("group" .. i, "group")
            root.children[i] = group
            for j = 1, 100 do
                group.children[j] = frame("row" .. i .. ":" .. j)
            end
        end
        local R = reader()
        local s = G.newInspector(R):capture(root, "fixture")
        t:assertEqual(#s.nodes, G.limits.nodes)
        t:assertFalse(s.complete)
        t:assertEqual(s.omissions[#s.omissions].reason, "nodes")
        t:assertTrue(R.total < 6000)
        local current = root
        root.children = {}
        for i = 1, 100 do
            current.children[1] = frame("depth" .. i, "group")
            current = current.children[1]
        end
        s = G.newInspector(reader()):capture(root, "fixture")
        t:assertEqual(#s.nodes, G.limits.depth + 1)
        t:assertEqual(s.omissions[1].reason, "depth")
        root.children = {}
        for i = 1, 129 do
            root.children[i] = frame("too-many" .. i)
        end
        s = G.newInspector(reader()):capture(root, "fixture")
        t:assertEqual(#s.nodes, 1)
        t:assertEqual(s.omissions[1].reason, "children")
    end,
    ["incremental work is bounded and a disappearing root discards partial results"] = function(t)
        local root = fixture()
        local R = reader()
        local I = G.newInspector(R)
        local job = I:begin(root, "fixture")
        t:assertFalse(I:step(job, 1))
        t:assertEqual(#job.snapshot.nodes, 1)
        t:assertTrue(R.total <= 12)
        root.visible = false
        t:assertTrue(I:step(job, 1))
        t:assertEqual(#job.snapshot.nodes, 0)
        t:assertEqual(job.snapshot.omissions[1].reason, "disappeared")
        t:assertTrue(G.validate(job.snapshot))
    end,
    ["root disappearing in final batch cannot leave an exportable capture"] = function(t)
        local root = frame("root", "window")
        local R = reader()
        R.children = function()
            root.visible = false
            return {}
        end
        local s = G.newInspector(R):capture(root, "fixture")
        t:assertEqual(#s.nodes, 0)
        t:assertEqual(s.omissions[1].reason, "disappeared")
    end,
    ["secret values are rejected before comparison or formatting"] = function(t)
        local saved = WowVision.secrets.isSecret
        local hidden = setmetatable({}, {
            __tostring = function()
                error("secret formatted")
            end,
        })
        WowVision.secrets.isSecret = function(v)
            return rawequal(v, hidden)
        end
        local ok, err = pcall(function()
            local root = frame("root", "window")
            local R = reader()
            R.bounds, R.enabled, R.identity, R.staticLabel =
                function()
                    return hidden
                end, function()
                    return hidden
                end, function()
                    return hidden
                end, function()
                    return hidden
                end
            local s = G.newInspector(R):capture(root, "fixture")
            t:assertEqual(s.nodes[1].enabled, "unknown")
            t:assertEqual(s.nodes[1].name, "label-1")
            s.schema = hidden
            t:assertFalse(G.validate(s))
            s.schema, s.nodes[1].parent = 1, hidden
            t:assertFalse(G.validate(s))
        end)
        WowVision.secrets.isSecret = saved
        if not ok then
            error(err)
        end
    end,
    ["validator rejects malformed hostile cyclic and oversized imports with fixed errors"] = function(t)
        local mutations = {
            function(s)
                s.schema = 2
            end,
            function(s)
                s.nodes[2].id = s.nodes[1].id
            end,
            function(s)
                s.nodes[2].parent = "fixture/n999"
            end,
            function(s)
                s.nodes[2].parent = s.nodes[2].id
            end,
            function(s)
                s.nodes[2].order = 0
            end,
            function(s)
                s.nodes[2].rect.width = -1
            end,
            function(s)
                s.nodes[2].rect.top = 0 / 0
            end,
            function(s)
                s.nodes[2].rect.left = math.huge
            end,
            function(s)
                s.nodes[2].name = "PRIVATE_TEXT"
            end,
            function(s)
                s.nodes[1].callback = function() end
            end,
            function(s)
                s.nodes[1].frame = {}
            end,
            function(s)
                s.nodes[2].rect = s.nodes[2]
            end,
            function(s)
                s.nodes[2] = nil
            end,
            function(s)
                s.nodes[1] = setmetatable({}, {
                    __index = function()
                        error("PRIVATE_META")
                    end,
                })
            end,
            function(s)
                s.omissions = { { reason = "PRIVATE_REASON", at = "fixture" } }
            end,
            function(s)
                s.nodes = {}
                for i = 1, 513 do
                    s.nodes[i] = {}
                end
            end,
            function(s)
                s.nodes = s
            end,
        }
        for _, mutate in ipairs(mutations) do
            local s = G.newInspector(reader()):capture(fixture(), "fixture")
            mutate(s)
            local valid, why = G.validate(s)
            t:assertFalse(valid)
            t:assertEqual(why, "invalid snapshot")
        end
    end,
    ["export is opt-in deep copied and clear preserves other diagnostics"] = function(t)
        local root = frame("root", "window")
        local D, lines, dump = diagnostic(function()
            return root
        end)
        D:run("status")
        t:assertEqual(lines[#lines], "Generic inspection: no capture.")
        D:run("export")
        t:assertNil(dump().genericWindow)
        D:run("inspect spellbook")
        t:assertNil(dump().genericWindow)
        D:run("status")
        t:assertTrue(lines[#lines]:find("not exported", 1, true))
        D:run("export")
        local saved = dump().genericWindow
        t:assertTrue(G.validate(saved))
        t:assertEqual(dump().unrelated[1], "keep")
        saved.nodes[1].name = "tamper"
        D:run("export")
        t:assertEqual(dump().genericWindow.nodes[1].name, "label-1")
        D:run("clear")
        t:assertNil(dump().genericWindow)
        t:assertEqual(dump().unrelated[1], "keep")
        D:run("export")
        t:assertEqual(lines[#lines], "Generic inspection: no capture.")
    end,
    ["closing or replacing a selected root invalidates export without another scan"] = function(t)
        local root = frame("root", "window")
        local D, lines, dump = diagnostic(function()
            return root
        end)
        D:run("inspect")
        root.visible = false
        D:run("export")
        t:assertNil(dump().genericWindow)
        t:assertEqual(lines[#lines], "Generic inspection: no capture.")
        root.visible = true
        D:run("inspect")
        root = frame("replacement", "window")
        D:run("status")
        t:assertEqual(lines[#lines], "Generic inspection: no capture.")
    end,
    ["no-window invalid selection and failed scan never echo arguments or export stale data"] = function(t)
        local root = frame("root", "window")
        local D, lines, dump = diagnostic(function()
            return root
        end)
        D:run("inspect")
        root = nil
        D:run("inspect")
        t:assertEqual(lines[#lines], "Generic inspection: no visible candidate.")
        D:run("export")
        t:assertNil(dump().genericWindow)
        D:run("inspect _G.PRIVATE_ARBITRARY_PATH()")
        t:assertEqual(lines[#lines], "Generic inspection: unknown candidate. Use spellbook.")
        D:run("browse")
        t:assertEqual(lines[#lines], "Generic inspection: use inspect [spellbook], status, export or clear.")
        for _, line in ipairs(lines) do
            strings(t, line)
        end
    end,
})

WowVision.testing.testRunner:addSuite("GenericWindowRetail", {
    ["real registered command uses fixed root and performs no input or label reads"] = function(t)
        local savedFrame, savedDump, savedSpeak = PlayerSpellsFrame, WowVisionDump, WowVision.speak
        local calls, lines = {}, {}
        local function fake(kind)
            local f = {}
            local function api(name, value)
                f[name] = function()
                    calls[name] = (calls[name] or 0) + 1
                    return value
                end
            end
            api("IsForbidden", false)
            api("IsVisible", true)
            api("GetObjectType", kind)
            api("GetEffectiveScale", 2)
            api("GetLeft", 10)
            api("GetTop", 100)
            api("GetWidth", 100)
            api("GetHeight", 20)
            api("IsEnabled", false)
            api("GetChecked", true)
            api("GetNumChildren", 0)
            for _, name in ipairs({ "GetText", "GetName", "GetScript", "SetFocus", "Click", "SetBinding", "GetTooltip" }) do
                f[name] = function()
                    calls[name] = (calls[name] or 0) + 1
                    error("PRIVATE_FORBIDDEN_API")
                end
            end
            return f
        end
        local root, edit, forbidden = fake("Frame"), fake("EditBox"), fake("Frame")
        forbidden.IsForbidden = function()
            return true
        end
        setmetatable(forbidden, {
            __index = function()
                error("forbidden descendant read")
            end,
        })
        for key in pairs(forbidden) do
            if key ~= "IsForbidden" then
                forbidden[key] = nil
            end
        end
        root.GetNumChildren = function()
            return 2
        end
        root.GetChildren = function()
            return edit, forbidden
        end
        PlayerSpellsFrame, WowVisionDump = root, { keep = true }
        WowVision.speak = function(_, line)
            lines[#lines + 1] = line
        end
        local ok, err = pcall(function()
            t:assertEqual(G.testCommand.name, "generic")
            G.testCommand.func("inspect spellbook")
            t:assertNil(WowVisionDump.genericWindow)
            G.testCommand.func("export")
            local s = WowVisionDump.genericWindow
            t:assertTrue(G.validate(s))
            t:assertEqual(#s.nodes, 2)
            t:assertEqual(s.nodes[1].name, "Spellbook")
            t:assertEqual(s.nodes[2].role, "edit")
            t:assertEqual(s.nodes[2].name, "label-2")
            t:assertEqual(s.nodes[2].enabled, "no")
            t:assertEqual(s.nodes[2].checked, "yes")
            equal(t, s.nodes[1].rect, { left = 0, top = 0, width = 200, height = 40 })
            t:assertEqual(s.omissions[1].reason, "forbidden")
            for _, name in ipairs({ "GetText", "GetName", "GetScript", "SetFocus", "Click", "SetBinding", "GetTooltip" }) do
                t:assertNil(calls[name])
            end
            G.testCommand.func("clear")
            t:assertNil(WowVisionDump.genericWindow)
            t:assertTrue(WowVisionDump.keep)
            PlayerSpellsFrame = nil
            G.testCommand.func("inspect")
            t:assertEqual(lines[#lines], "Generic inspection: no visible candidate.")
        end)
        PlayerSpellsFrame, WowVisionDump, WowVision.speak = savedFrame, savedDump, savedSpeak
        if not ok then
            error(err)
        end
    end,
    ["missing secret and throwing forbidden guards all refuse before any other call"] = function(t)
        local savedSecret = WowVision.secrets.isSecret
        local hidden = {}
        WowVision.secrets.isSecret = function(v)
            return rawequal(v, hidden)
        end
        local ok, err = pcall(function()
            for _, guard in ipairs({
                function()
                    return hidden
                end,
                function()
                    error("PRIVATE_FAILURE")
                end,
                false,
            }) do
                local f = { IsForbidden = guard }
                setmetatable(f, {
                    __index = function()
                        error("forbidden property")
                    end,
                })
                local s = G.newInspector(G.RetailReader):capture(f, "fixture")
                t:assertEqual(#s.nodes, 0)
                t:assertEqual(s.omissions[1].reason, "disappeared")
                strings(t, s)
            end
        end)
        WowVision.secrets.isSecret = savedSecret
        if not ok then
            error(err)
        end
    end,
    ["semantic identities include ancestry and role while captions never authorize identity"] = function(t)
        local a, b = frame("same", "group", { frame("local-key") }), frame("other", "group", { frame("local-key") })
        local root = frame("root", "window", { a, b })
        local I = G.newInspector(reader())
        local s = I:capture(root, "fixture")
        t:assertEqual(#s.nodes, 5)
        t:assertTrue(s.complete)
        t:assertNotEqual(s.nodes[3].id, s.nodes[5].id)
        a.children[1].role = "checkbox"
        local after = I:capture(root, "fixture")
        t:assertNotEqual(s.nodes[3].id, after.nodes[3].id)
        t:assertEqual(s.nodes[5].id, after.nodes[5].id)
    end,
    ["reader bounds child enumeration and discards API errors"] = function(t)
        local calls = 0
        local f = {
            GetNumChildren = function()
                return 129
            end,
            GetChildren = function()
                calls = calls + 1
            end,
        }
        t:assertNil(G.RetailReader:children(f, 128))
        t:assertEqual(calls, 0)
        f.GetNumChildren = function()
            return 1
        end
        f.GetChildren = function()
            error("PRIVATE_API_ERROR")
        end
        t:assertNil(G.RetailReader:children(f, 128))
        f.GetEffectiveScale = function()
            return math.huge
        end
        t:assertNil(G.RetailReader:bounds(f))
    end,
})

WowVision.testing.testRunner:addSuite("GenericWindowBounds", {
    ["visited frames and omission records remain bounded even when most frames are excluded"] = function(t)
        local root = frame("root", "window")
        for i = 1, 100 do
            local group = frame("group" .. i, "group")
            root.children[i] = group
            for j = 1, 100 do
                local child = frame("hidden" .. j)
                child.visible = false
                group.children[j] = child
            end
        end
        local R, I = reader(), nil
        I = G.newInspector(R)
        local job = I:begin(root, "fixture")
        while not I:step(job, 1) do
        end
        t:assertEqual(job.visits, G.limits.nodes)
        t:assertTrue(#job.snapshot.nodes < 10)
        t:assertEqual(#job.snapshot.omissions, G.limits.omissions)
        t:assertEqual(job.snapshot.omissions[G.limits.omissions].reason, "omissions")
        t:assertTrue(G.validate(job.snapshot))
        t:assertTrue(R.total < 3000)
    end,
    ["reviewed synthetic sample validates and malformed saved containers are preserved"] = function(t)
        t:assertTrue(G.validate(dofile("docs/generic-window-sample.lua")))
        local root = frame("root", "window")
        local dump = setmetatable({ keep = "existing" }, {})
        local original, line = dump, nil
        local D = G.newDiagnostics(
            function()
                return root
            end,
            reader(),
            function(text)
                line = text
            end,
            function()
                return dump
            end,
            function(v)
                dump = v
            end
        )
        D:run("inspect")
        D:run("export")
        t:assertEqual(line, "Generic inspection: saved diagnostics unavailable.")
        t:assertEqual(dump, original)
        t:assertEqual(dump.keep, "existing")
    end,
})
