-- Insert after acquiring the LOCAL Solo lease and before enabling the world.
do
	local Schema=require(script.Parent.persistence.SaveSchema)
	local Codec=require(script.Parent.persistence.Codec)
	local saved=assert(Schema.decode(store.getFresh("user:"..string.format("%.0f",userId)),userId))
	local slices=world.snapshot().slices
	local result={day=world.time().day,activeMs=world.time().activeTimeMs,
		sameWorld=world.context().worldId==saved.account.worldId,sameRun=world.context().runId==saved.run.runId,
		sameTime=world.time().activeTimeMs==saved.run.activeTimeMs,scope={}}
	for _,k in {"inventory","facilities","jobs","power","robots","player","runProgress"} do
		local stored=saved.run.slices[k] or {}
		local actual=slices[k] or {}
		local n=0
		for _ in stored do n+=1 end
		local a,b=assert(Codec.fingerprint(actual)),assert(Codec.fingerprint(stored))
		result.scope[k]={equal=a==b,keys=n}
	end
	result.accountProgress=Codec.fingerprint(slices.accountPlayer or {})==Codec.fingerprint(saved.account.player or {})
	script:SetAttribute("RestoredBeforeActivation",HttpService:JSONEncode(result))
end
