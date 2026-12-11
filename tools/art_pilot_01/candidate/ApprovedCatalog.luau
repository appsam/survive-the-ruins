--!strict
export type Row = {
    assetId: string?, ownerId: string?, ownerType: string?, universeId: string?,
    kind: string, enabled: boolean, permissionVerified: boolean,
}
export type Target = {ownerId: string, ownerType: string, universeId: string}
local function decimal(value: string?): boolean
    return value ~= nil and value:match("^[1-9]%d*$") ~= nil
end
local function resolve(rows: {[string]: Row}, target: Target, key: string, kind: string): string?
    local row = rows[key]
    if not row or row.kind ~= kind or not row.enabled or not row.permissionVerified then return nil end
    if target.ownerType ~= "User" and target.ownerType ~= "Group" then return nil end
    if not decimal(target.ownerId) or not decimal(target.universeId) or not decimal(row.assetId) then return nil end
    if row.ownerType ~= target.ownerType or row.ownerId ~= target.ownerId or row.universeId ~= target.universeId then return nil end
    return "rbxassetid://" .. (row.assetId :: string)
end
return {resolve=resolve}
