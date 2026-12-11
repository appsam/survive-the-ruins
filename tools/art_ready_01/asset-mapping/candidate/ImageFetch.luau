--!strict
-- Pass only URIs returned by AssetApproval.resolve. Call lazily for the active UI selection.
local content = game:GetService("ContentProvider")
return function(uri: string, done: (boolean) -> ())
    task.spawn(function()
        local loaded=false
        local ok=pcall(function()
            content:PreloadAsync({uri}, function(_, status)
                loaded=status==Enum.AssetFetchStatus.Success
            end)
        end)
        done(ok and loaded)
    end)
end
