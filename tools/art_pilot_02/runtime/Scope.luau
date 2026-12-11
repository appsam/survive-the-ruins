--!strict
-- Only the build-local manifest is trusted. Never accept a client request, URL or a remote mapping.
local bindings = require("./PilotBindings")
local expected: {[string]: string} = {}
for _, spec in bindings do
    for _, key in spec.meshes do expected[key] = "Mesh" end
    for _, key in spec.channels do expected[key] = "Image" end
    if spec.slot then expected[spec.slot] = "Image" end
    if spec.detail then expected[spec.detail] = "Image" end
end
table.freeze(expected)

local function positive(id: any): boolean
    return type(id) == "string" and #id <= 19 and string.match(id, "^[1-9][0-9]*$") ~= nil
        and (#id < 19 or id <= "9223372036854775807")
end
local function numberId(n: any): string?
    return if type(n) == "number" and n > 0 and n % 1 == 0 and n < 2^53 then string.format("%.0f", n) else nil
end
local function open(book: any, identity: any, sourceHashes: {read [string]: string}): (any?, string?)
    if type(book) ~= "table" or book.enabled ~= true or book.profile ~= "REGISTERED_PILOT" then
        return nil, "DISABLED"
    end
    local target = book.target
    if type(target) ~= "table" or type(identity) ~= "table"
        or (target.ownerType ~= "Group" and target.ownerType ~= "User")
        or not positive(target.ownerId) or not positive(target.universeId) or not positive(target.placeId)
        or target.ownerId ~= numberId(identity.creatorId) or target.ownerType ~= identity.creatorType
        or target.universeId ~= numberId(identity.gameId) or target.placeId ~= numberId(identity.placeId) then
        return nil, "TARGET_MISMATCH"
    end
    if book.scopeApproved ~= true or book.rightsVerified ~= true or book.privateVerified ~= true
        or book.costRobux ~= 0 or type(book.rows) ~= "table" then return nil, "APPROVAL_REQUIRED" end
    local rows: {[string]: any} = {}
    local ids: {[string]: boolean} = {}
    for key, row in book.rows do
        if not expected[key] or type(row) ~= "table" then return nil, "UNEXPECTED_ROW" end
        if row.enabled == true then
            if row.kind ~= expected[key] or not positive(row.assetId) or ids[row.assetId]
                or row.ownerId ~= target.ownerId or row.ownerType ~= target.ownerType or row.universeId ~= target.universeId
                or row.permissionVerified ~= true or row.privacy ~= "Restricted" or row.moderation ~= "Approved"
                or not sourceHashes[key] or row.fileSHA256 ~= sourceHashes[key] then
                return nil, "ROW_NOT_APPROVED"
            end
            ids[row.assetId] = true
            rows[key] = table.freeze(table.clone(row))
        end
    end
    if next(rows) == nil then return nil, "EMPTY" end
    return table.freeze({profile=book.profile, target=table.freeze(table.clone(target)), rows=table.freeze(rows)}), nil
end
return table.freeze({open=open, expected=expected})
