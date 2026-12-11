--!strict
local provider = game:GetService("ContentProvider")
local function fetch(uri: string, done: (boolean) -> ()): () -> ()
    local live = true
    local thread = task.defer(function()
        local loaded = false
        local ok = pcall(function()
            provider:PreloadAsync({uri}, function(_, status)
                loaded = status == Enum.AssetFetchStatus.Success
            end)
        end)
        if live then live = false; done(ok and loaded) end
    end)
    return function()
        if live then
            live = false
            task.cancel(thread)
        end
    end
end
local function after(seconds: number, callback: () -> ()): () -> ()
    local timer = task.delay(seconds, callback)
    return function() task.cancel(timer) end
end
return {fetch=fetch, after=after}
