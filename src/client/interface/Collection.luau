--!strict
export type Producer = { definitionId: string, outputs: {string} }
export type Storage = { id: string, name: string, definitionId: string? }
export type Options = { enabled: boolean, producers: {Producer}, storages: {Storage} }
export type Selection = { producer: string?, output: string?, storage: string? }

local Collection = {}
Collection.previewProducers = {
	{ definitionId = "FAC-11", outputs = { "MAT-01" } },
	{ definitionId = "FAC-12", outputs = { "MAT-03" } },
	{ definitionId = "FAC-13", outputs = { "MAT-02", "MAT-04" } },
} :: {Producer}

function Collection.producer(options: Options, id: string?): Producer?
	for _, entry in options.producers do
		if entry.definitionId == id then return entry end
	end
	return nil
end

function Collection.normalize(options: Options, selection: Selection)
	local source = Collection.producer(options, selection.producer) or options.producers[1]
	selection.producer = if source then source.definitionId else nil
	if not source or not selection.output or not table.find(source.outputs, selection.output) then
		selection.output = if source then source.outputs[1] else nil
	end
	for _, storage in options.storages do
		if storage.id == selection.storage then return end
	end
	selection.storage = if options.storages[1] then options.storages[1].id else nil
end

function Collection.payload(options: Options?, selection: Selection, robotId: string?): {[string]: string}?
	if not options or not options.enabled or not robotId or not selection.output or not selection.storage then
		return nil
	end
	local source = Collection.producer(options, selection.producer)
	if not source or not table.find(source.outputs, selection.output) then return nil end
	for _, storage in options.storages do
		if storage.id == selection.storage then
			return { robotId = robotId, mode = "COLLECT", targetId = source.definitionId,
				resourceId = selection.output, storageId = storage.id }
		end
	end
	return nil
end
return table.freeze(Collection)
