--!strict
-- Preload the actual mesh or a disposable image host. A bare URI can be
-- interpreted as the wrong asset type by the engine.
local provider = game:GetService("ContentProvider")
local storage = game:GetService("ReplicatedStorage")

local function meshFor(uri: string): Instance?
    local folder = storage:FindFirstChild("PilotTemplates")
    if folder then
        for _, part in folder:GetDescendants() do
            if part:IsA("MeshPart") and part.MeshId == uri then
                return part
            end
        end
    end
    return nil
end

local function fetch(uri: string, done: (boolean) -> ()): () -> ()
    local live = true
    local host: ImageLabel? = nil
    local function release()
        local old = host
        host = nil
        if old then old:Destroy() end
    end
    local thread = task.defer(function()
        local success = false
        local ok = pcall(function()
            local object = meshFor(uri)
            if not object then
                local image = Instance.new("ImageLabel")
                host = image
                image.Image = uri
                object = image
            end
            local targets: {Instance} = {object :: Instance}
            provider:PreloadAsync(targets, function(id, status)
                if id == uri and status == Enum.AssetFetchStatus.Success then
                    success = true
                end
            end)
        end)
        release()
        if live then
            live = false
            done(ok and success)
        end
    end)
    return function()
        if live then
            live = false
            release()
            task.cancel(thread)
        end
    end
end

local function after(seconds: number, callback: () -> ()): () -> ()
    local timer = task.delay(seconds, callback)
    return function() task.cancel(timer) end
end

return {fetch=fetch, after=after}
