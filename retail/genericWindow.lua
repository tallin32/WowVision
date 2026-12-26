-- Retail-only, explicit diagnostics. No hooks, updates, windows, bindings or actions.
local G = WowVision.genericWindow
local module = WowVision.base:createModule("genericWindow")
local L = module.L
module:setLabel(L["Generic Window Inspection"])
local Reader = {}
G.RetailReader = Reader
local function call(frame, method, ...)
    if G.isSecret(frame) or frame == nil then
        return nil
    end
    local ok, value = pcall(function(...)
        local fn = frame[method]
        if type(fn) ~= "function" then
            return nil
        end
        return fn(frame, ...)
    end, ...)
    if not ok or G.isSecret(value) then
        return nil
    end
    return value
end
function Reader:allowed(frame)
    -- A missing/secret/refused guard is a refusal, never permission.
    return call(frame, "IsForbidden") == false
end
function Reader:visible(frame)
    return call(frame, "IsVisible")
end
function Reader:identity(frame)
    -- Only reviewed semantics may become stable identities. Frame names and
    -- addresses are neither private-safe keys nor proof of a pooled row's content.
    if frame == _G.PlayerSpellsFrame then
        return "spellbook-root"
    end
    return nil
end
function Reader:staticLabel(frame)
    if frame == _G.PlayerSpellsFrame then
        return "spellbook"
    end
    return nil
end
function Reader:role(frame)
    local kind = call(frame, "GetObjectType")
    local roles =
        { Button = "button", CheckButton = "checkbox", EditBox = "edit", FontString = "text", Frame = "group" }
    return type(kind) == "string" and roles[kind] or "unknown"
end
function Reader:enabled(frame)
    return call(frame, "IsEnabled")
end
function Reader:checked(frame)
    return call(frame, "GetChecked")
end
function Reader:bounds(frame)
    -- Physical screen units, shared by every frame regardless of effective scale.
    local scale = call(frame, "GetEffectiveScale")
    if not G.finite(scale, 0.01, 100) then
        return nil
    end
    local left, top = call(frame, "GetLeft"), call(frame, "GetTop")
    local width, height = call(frame, "GetWidth"), call(frame, "GetHeight")
    if
        not G.finite(left, -100000, 100000)
        or not G.finite(top, -100000, 100000)
        or not G.finite(width, 0, 100000)
        or not G.finite(height, 0, 100000)
    then
        return nil
    end
    return { left = left * scale, top = top * scale, width = width * scale, height = height * scale }
end
function Reader:children(frame, limit)
    local count = call(frame, "GetNumChildren")
    if not G.integer(count, 0, limit) then
        return nil
    end
    if count == 0 then
        return {}
    end
    local ok, result = pcall(function()
        return { frame:GetChildren() }
    end)
    if not ok or G.array(result, limit) ~= count then
        return nil
    end
    return result
end

-- Injectable resolver for offline diagnostics. The only live candidate is a
-- fixed global, never an evaluated user path. Identifier pending live confirmation.
function G.newDiagnostics(resolve, reader, say, getDump, setDump)
    local inspector, latest, latestRoot = G.newInspector(reader), nil, nil
    local exported = false
    local D = {}
    function D:run(args)
        -- Resolve afresh before status/export too: a closed or replaced root
        -- invalidates the previous generation without walking its tree again.
        if latest then
            local ok, current = pcall(resolve)
            if not ok or G.isSecret(current) or current ~= latestRoot or not inspector:isAvailable(current) then
                latest, latestRoot, exported = nil, nil, false
            end
        end
        local command, selection = args:match("^%s*(%S*)%s*(.-)%s*$")
        if command == "inspect" then
            latest, latestRoot = nil, nil -- a failed scan must not leave an exportable stale capture
            exported = false
            if selection ~= "" and selection ~= "spellbook" then
                say("Generic inspection: unknown candidate. Use spellbook.")
                return
            end
            local ok, root = pcall(resolve)
            if not ok or G.isSecret(root) or root == nil then
                say("Generic inspection: no visible candidate.")
                return
            end
            local snapshot = inspector:capture(root, "spellbook")
            if snapshot == nil or #snapshot.nodes == 0 then
                say("Generic inspection: no visible candidate.")
                return
            end
            latest, latestRoot = snapshot, root
            say(
                "Generic inspection: spellbook, generation %d, %d nodes, %d omissions.",
                latest.generation,
                #latest.nodes,
                #latest.omissions
            )
        elseif command == "status" and selection == "" then
            if latest == nil then
                say("Generic inspection: no capture.")
            else
                say(
                    "Generic inspection: spellbook, generation %d, %d nodes, %d omissions, %s.",
                    latest.generation,
                    #latest.nodes,
                    #latest.omissions,
                    exported and "exported" or "not exported"
                )
            end
        elseif command == "export" and selection == "" then
            local clean = latest and G.sanitize(latest)
            if clean == nil then
                say("Generic inspection: no capture.")
                return
            end
            local dump = getDump()
            if dump == nil then
                dump = {}
                setDump(dump)
            elseif not G.plain(dump) then
                say("Generic inspection: saved diagnostics unavailable.")
                return
            end
            dump.genericWindow = clean
            exported = true
            say("Generic inspection: exported. Reload or normal logout saves the capture to disk.")
        elseif command == "clear" and selection == "" then
            local dump = getDump()
            if G.plain(dump) then
                dump.genericWindow = nil
            end
            latest, latestRoot, exported = nil, nil, false
            say("Generic inspection: cleared. The next normal save updates disk.")
        else
            say("Generic inspection: use inspect [spellbook], status, export or clear.")
        end
    end
    return D
end
local diagnostic = G.newDiagnostics(
    function()
        return _G.PlayerSpellsFrame
    end,
    Reader,
    function(text, ...)
        WowVision:speak(string.format(L[text], ...))
    end,
    function()
        return WowVisionDump
    end,
    function(value)
        WowVisionDump = value
    end
)
module:registerCommand({
    name = "generic",
    description = "Read-only Retail inspection: inspect [spellbook], status, export, clear",
    func = function(args)
        diagnostic:run(args)
    end,
})
