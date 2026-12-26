local G = WowVision.genericWindow
local Inspector = {}
Inspector.__index = Inspector

-- Reader contract: allowed, visible, identity (verified semantic string), role,
-- bounds (physical coordinates), state, staticLabel (reviewed key), children
-- (bounded dense array). Missing/refused/secret answers are unavailable. No
-- text, script, action, focus or input API belongs to this contract.
function G.newInspector(reader)
    return setmetatable({ reader = reader, generation = 0, keys = {}, nextKey = 0 }, Inspector)
end
local function read(self, method, frame, ...)
    local fn = self.reader[method]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, self.reader, frame, ...)
    if not ok or G.isSecret(value) then
        return nil
    end
    return value
end
local function omit(job, reason, at)
    job.snapshot.complete = false
    local list = job.snapshot.omissions
    if #list < G.limits.omissions then
        list[#list + 1] = { reason = reason, at = at or job.snapshot.root }
    else
        list[G.limits.omissions] = { reason = "omissions", at = job.snapshot.root }
    end
end
local function bounds(v)
    return G.plain(v)
        and G.finite(v.left, -100000, 100000)
        and G.finite(v.top, -100000, 100000)
        and G.finite(v.width, 0, 100000)
        and G.finite(v.height, 0, 100000)
end
local function state(value)
    if value == true then
        return "yes"
    end
    if value == false then
        return "no"
    end
    return "unknown"
end
function Inspector:isAvailable(root)
    return read(self, "allowed", root) == true and read(self, "visible", root) == true
end
function Inspector:begin(root, rootId)
    self.generation = self.generation % 1000000000 + 1
    rootId = rootId == "spellbook" and "spellbook" or "fixture"
    local job = {
        visits = 0,
        root = root,
        stack = { { frame = root, order = 1, depth = 0 } },
        visited = {},
        identities = {},
        snapshot = {
            schema = 1,
            client = "retail",
            root = rootId,
            generation = self.generation,
            complete = true,
            nodes = {},
            omissions = {},
        },
    }
    return job
end
function Inspector:step(job, budget)
    if job.done then
        return true
    end
    budget = G.integer(budget, 1, G.limits.work) and budget or G.limits.work
    -- Guard before EVERY root property read; a closed/restricted root invalidates
    -- the entire pending generation. No old frame registry survives this capture.
    if not self:isAvailable(job.root) then
        job.snapshot.nodes = {}
        job.snapshot.omissions = {}
        omit(job, "disappeared")
        job.stack, job.done = {}, true
        return true
    end
    for _ = 1, budget do
        local item = table.remove(job.stack)
        if item == nil then
            job.done = true
            return true
        end
        local f, s = item.frame, job.snapshot
        local at = item.parent or s.root
        if job.visits >= G.limits.nodes then
            omit(job, "nodes", at)
            job.stack, job.done = {}, true
            return true
        elseif job.visited[f] then
            job.visits = job.visits + 1
            omit(job, "cycle", at)
        else
            job.visits = job.visits + 1
            job.visited[f] = true
            -- Forbidden descendants are never queried for any other property.
            if read(self, "allowed", f) ~= true then
                omit(job, "forbidden", at)
            elseif read(self, "visible", f) ~= true then
                omit(job, "hidden", at)
            else
                local role = read(self, "role", f)
                if type(role) ~= "string" or not G.roles[role] then
                    role = "unknown"
                end
                local key = read(self, "identity", f)
                local stable = type(key) == "string" and #key > 0 and #key <= 128
                if stable then
                    key = (item.parent or s.root) .. ":" .. role .. ":" .. key
                end
                if stable and job.identities[key] then
                    omit(job, "identity", at)
                else
                    local token
                    if stable then
                        job.identities[key] = true
                        token = self.keys[key]
                    end
                    if token == nil then
                        self.nextKey = self.nextKey + 1
                        token = self.nextKey
                        -- Bound retained identity metadata as well as each capture.
                        if stable and self.nextKey <= 4096 then
                            self.keys[key] = token
                        else
                            stable = false
                        end
                    end
                    local nodeId = item.parent and s.root .. "/n" .. token or s.root
                    local n = {
                        id = nodeId,
                        parent = item.parent,
                        order = item.order,
                        role = item.parent and role or "window",
                        visible = "yes",
                        enabled = state(read(self, "enabled", f)),
                        checked = state(read(self, "checked", f)),
                        action = "inspect",
                        transient = not stable or item.transient == true,
                        geometry = "unknown",
                    }
                    local label = read(self, "staticLabel", f)
                    if type(label) == "string" and G.labels[label] then
                        n.name, n.nameSource = G.labels[label], "static"
                    else
                        n.name, n.nameSource = "label-" .. (#s.nodes + 1), "redacted"
                    end
                    local rect = read(self, "bounds", f)
                    if item.parent == nil then
                        job.origin = bounds(rect) and rect or nil
                    end
                    if bounds(rect) and job.origin then
                        n.rect = {
                            left = rect.left - job.origin.left,
                            top = job.origin.top - rect.top,
                            width = rect.width,
                            height = rect.height,
                        }
                        if bounds(n.rect) then
                            n.geometry = "known"
                        else
                            n.rect = nil
                        end
                    end
                    if n.geometry == "unknown" then
                        omit(job, "geometry", nodeId == s.root and nil or at)
                    end
                    s.nodes[#s.nodes + 1] = n
                    if item.depth >= G.limits.depth then
                        omit(job, "depth", n.id)
                    else
                        local children = read(self, "children", f, G.limits.children)
                        local count = G.array(children, G.limits.children)
                        if count == nil then
                            omit(job, "children", n.id)
                        else
                            -- A DFS frontier is bounded by depth * children; never
                            -- copy or enumerate an unbounded reader result.
                            for i = count, 1, -1 do
                                local child = children[i]
                                if G.isSecret(child) or (type(child) ~= "table" and type(child) ~= "userdata") then
                                    omit(job, "unavailable", n.id)
                                else
                                    job.stack[#job.stack + 1] = {
                                        frame = child,
                                        parent = n.id,
                                        order = i,
                                        depth = item.depth + 1,
                                        transient = n.transient,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end
function Inspector:capture(root, rootId)
    local job = self:begin(root, rootId)
    while not self:step(job) do
    end
    if not self:isAvailable(root) then
        job.snapshot.nodes, job.snapshot.omissions = {}, {}
        omit(job, "disappeared")
    end
    return G.sanitize(job.snapshot)
end
