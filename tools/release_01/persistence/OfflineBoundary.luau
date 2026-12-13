--!strict
-- This candidate is not connected to Main. Its caller cannot enable remote services.
local Memory = require("@game/ServerScriptService/Server/persistence/MemoryDataStore")
local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local ReceiptPort = require("@game/ServerScriptService/Server/persistence/ReceiptPort")

type MemoryProfile = {
    read store: typeof(Memory(function() return 0 end)),
    read resolveProduct: (number) -> ReceiptPort.Product?,
    read processReceipt: (ReceiptPort.Receipt) -> ReceiptPort.Decision,
    read requestPurchase: () -> string,
    read cloud:boolean, read checkout:boolean,
}
local function open(profile:string, wallMs:()->number):(MemoryProfile?,string?)
    if profile ~= "MEMORY" then return nil, "EXTERNAL_SERVICES_DISABLED" end
    return table.freeze({
        store=Memory(wallMs),
        resolveProduct=function(_id:number):ReceiptPort.Product? return nil end,
        processReceipt=function(_request:ReceiptPort.Receipt):ReceiptPort.Decision
            return "NotProcessedYet"
        end,
        requestPurchase=function():string return "PRICE_UNAVAILABLE" end,
        cloud=false, checkout=false,
    }),nil
end

-- This retries synchronous failures only. It cannot interrupt a yielding DataStore call.
-- The 16 second variant is an isolated experiment, never selected by a live host.
local function drain(session:Session.Controller, monotonicMs:()->number, wait100ms:()->(), trial:"EXTRA_RETRY"?)
    local budget = if trial=="EXTRA_RETRY" then 16000 else 8000
    local deadline = monotonicMs()+budget
    local attempts = budget/100
    return function():(string,number)
        for i=1,attempts do
            if monotonicMs()>=deadline then return "SAVE_UNCONFIRMED", i-1 end
            local row,failure = session.close()
            if row then
                if row.meta.lease.expiresAtUnixMs~=0 then return "SAVE_UNCONFIRMED", i end
                if monotonicMs()>=deadline then return "LATE_RELEASE_ACK",i end
                return "LEASE_RELEASED",i
            end
            if failure~="BUSY" and failure~="UNAVAILABLE" and failure~="RETRY_PENDING" then
                return failure or "SAVE_UNCONFIRMED",i
            end
            wait100ms()
        end
        return "SAVE_UNCONFIRMED",attempts
    end
end
return table.freeze({open=open,drain=drain})
