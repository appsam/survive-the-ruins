--!strict
export type Entry = {enabled: boolean, assetId: string?, assetOwnerId: string?, universeId: string?, permissionVerified: boolean}
local function resolve(row: Entry?, expectedOwner: string, experience: string): string?
    if not row or not row.enabled or not row.permissionVerified then return nil end
    if expectedOwner=="" or experience=="" or row.assetOwnerId~=expectedOwner or row.universeId~=experience then return nil end
    local id=row.assetId
    if not id or not id:match("^[1-9]%d*$") then return nil end
    return "rbxassetid://"..id
end
return {resolve=resolve}
