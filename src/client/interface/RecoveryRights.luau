--!strict

type Rights = { read state: string, read revision: number? }
type View = { read runId: string, read sessionNonce: string, read rightsStatus: Rights? }
type Result = "CONFIRMED" | "PENDING" | "UNAVAILABLE"

local function classify(view: View?, runId: string, nonce: string, deathRevision: number, phase: unknown): Result
	if phase ~= "DEAD_PENDING" or not view or view.runId ~= runId or view.sessionNonce ~= nonce then
		return "PENDING"
	end
	local rights = view.rightsStatus
	if rights and rights.state == "UNAVAILABLE" then return "UNAVAILABLE" end
	if rights and rights.state == "CONFIRMED" and rights.revision == deathRevision then return "CONFIRMED" end
	return "PENDING"
end

return table.freeze({ classify = classify })
