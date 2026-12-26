-- Data-only schema. Never execute an imported SavedVariables file.
local G = {}
WowVision.genericWindow = G
G.limits = { nodes = 512, depth = 32, children = 128, omissions = 128, work = 32 }
G.labels = { spellbook = "Spellbook", close = "Close" }
G.roles = { window = true, group = true, button = true, checkbox = true, edit = true, text = true, unknown = true }
G.reasons = {
    omissions = true,
    forbidden = true,
    hidden = true,
    unavailable = true,
    geometry = true,
    cycle = true,
    identity = true,
    depth = true,
    nodes = true,
    children = true,
    disappeared = true,
}
local function secret(v)
    return WowVision.secrets.isSecret(v)
end
G.isSecret = secret
local function plain(v)
    return not secret(v) and type(v) == "table" and getmetatable(v) == nil
end
G.plain = plain
local function finite(v, min, max)
    return not secret(v) and type(v) == "number" and v == v and v >= min and v <= max
end
G.finite = finite
local function integer(v, min, max)
    return finite(v, min, max) and v == math.floor(v)
end
G.integer = integer
local function fields(t, allowed)
    if not plain(t) then
        return false
    end
    local count = 0
    for k in pairs(t) do
        count = count + 1
        if count > 24 or secret(k) or not allowed[k] then
            return false
        end
    end
    return true
end
local function array(t, limit)
    if not plain(t) then
        return nil
    end
    local n = 0
    for k in pairs(t) do
        n = n + 1
        if n > limit or not integer(k, 1, limit) then
            return nil
        end
    end
    for i = 1, n do
        if secret(rawget(t, i)) or rawget(t, i) == nil then
            return nil
        end
    end
    return n
end
G.array = array
local function enum(v, set)
    return not secret(v) and type(v) == "string" and set[v] == true
end
local states = { yes = true, no = true, unknown = true }
local roots = { spellbook = true, fixture = true }
local function id(v)
    return not secret(v)
        and type(v) == "string"
        and #v <= 96
        and (v == "spellbook" or v == "fixture" or v:match("^spellbook/n%d+$") or v:match("^fixture/n%d+$"))
end
-- Fixed errors are intentional: no supplied keys, values or API errors in diagnostics.
function G.validate(s)
    local function invalid()
        return false, "invalid snapshot"
    end
    if
        not fields(s, {
            schema = true,
            client = true,
            generation = true,
            root = true,
            complete = true,
            nodes = true,
            omissions = true,
        })
    then
        return invalid()
    end
    if
        secret(s.schema)
        or s.schema ~= 1
        or secret(s.client)
        or s.client ~= "retail"
        or not integer(s.generation, 1, 1000000000)
        or not enum(s.root, roots)
        or secret(s.complete)
        or type(s.complete) ~= "boolean"
    then
        return invalid()
    end
    local count, omissions = array(s.nodes, G.limits.nodes), array(s.omissions, G.limits.omissions)
    if count == nil or omissions == nil or (s.complete and omissions > 0) then
        return invalid()
    end
    local seen, orders = {}, {}
    for i = 1, count do
        local n = s.nodes[i]
        if
            not fields(n, {
                id = true,
                parent = true,
                order = true,
                role = true,
                name = true,
                nameSource = true,
                rect = true,
                geometry = true,
                visible = true,
                enabled = true,
                checked = true,
                action = true,
                transient = true,
            })
            or not id(n.id)
            or seen[n.id]
            or not enum(n.role, G.roles)
            or not integer(n.order, 1, G.limits.children)
            or not enum(n.visible, states)
            or not enum(n.enabled, states)
            or not enum(n.checked, states)
            or secret(n.parent)
            or secret(n.rect)
            or secret(n.action)
            or n.action ~= "inspect"
            or secret(n.transient)
            or type(n.transient) ~= "boolean"
        then
            return invalid()
        end
        if i == 1 then
            if n.id ~= s.root or n.parent ~= nil or n.role ~= "window" or n.order ~= 1 then
                return invalid()
            end
        elseif not id(n.parent) or not seen[n.parent] or n.id == s.root then
            return invalid()
        end
        local siblings = orders[n.parent or ""] or {}
        if siblings[n.order] then
            return invalid()
        end
        siblings[n.order] = true
        orders[n.parent or ""] = siblings
        if secret(n.nameSource) or secret(n.name) or type(n.name) ~= "string" then
            return invalid()
        end
        if n.nameSource == "static" then
            local known = false
            for _, label in pairs(G.labels) do
                if n.name == label then
                    known = true
                end
            end
            if not known then
                return invalid()
            end
        elseif n.nameSource ~= "redacted" or n.name ~= "label-" .. i then
            return invalid()
        end
        if secret(n.geometry) then
            return invalid()
        end
        if n.geometry == "known" then
            if
                not fields(n.rect, { left = true, top = true, width = true, height = true })
                or not finite(n.rect.left, -100000, 100000)
                or not finite(n.rect.top, -100000, 100000)
                or not finite(n.rect.width, 0, 100000)
                or not finite(n.rect.height, 0, 100000)
            then
                return invalid()
            end
        elseif n.geometry ~= "unknown" or n.rect ~= nil then
            return invalid()
        end
        seen[n.id] = true
    end
    for i = 1, omissions do
        local o = s.omissions[i]
        if
            not fields(o, { reason = true, at = true })
            or not enum(o.reason, G.reasons)
            or not id(o.at)
            or (o.at ~= s.root and not seen[o.at])
        then
            return invalid()
        end
    end
    return true
end

-- Rebuild from the allowlist, including nested tables, so no live references or
-- extra fields survive persistence. Validation bounds the copy and refuses unsafe data.
function G.sanitize(s)
    if not G.validate(s) then
        return nil, "invalid snapshot"
    end
    local function copy(value)
        if type(value) ~= "table" then
            return value
        end
        local result = {}
        for key, v in pairs(value) do
            result[key] = copy(v)
        end
        return result
    end
    return copy(s)
end
