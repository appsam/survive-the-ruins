--!strict

local State = require("../types/State")

export type Recipe = { id: string, name: string }
export type Item = {
	id: string,
	contentId: string?,
	name: string,
	quantity: number,
	equipSlot: State.EquipSlot?,
	usable: boolean?, robot: boolean?, build: boolean?, durability: number?,
}
export type Build = { recipeId: string, itemId: string?, contentId: string?, name: string, gridStuds: number, width: number, depth: number }
export type Refund = {contentId:string, quantity:number, destination:string, itemId:string?}
export type Meter = {
	facilityId:string, definitionId:string, gridId:string?, generatedE:number?, consumedE:number?,
	storedE:number?, capacityE:number?, generationStatus:string?, chargerSupply:string?,
}
export type View = {
	rightsStatus: {state:string, revision:number?}?,
	power: {windowStartMs:number, windowEndMs:number, meters:{Meter}}?,
	version: number,
	runId: string,
	sessionNonce: string,
	viewRevision: number,
	offers:{[string]:{owned:boolean?}}?, wardrobe:{owned:{[string]:boolean},equipped:{[string]:string},canSelect:boolean}?,
	journal: {records:{[string]:number}, milestones:{[string]:boolean}}?,
	collectOptions: { enabled: boolean, producers: {{definitionId: string, outputs: {string}}}, storages: {{id: string, name: string, definitionId: string?}} }?,
	weaponDetail: {reserve: number, reloading: boolean}?, durabilityCaps: {[string]: number}?,
	jobProgress: {stationId:string, jobId:string, remainingSeconds:number,status:string, cancelReturn:{Refund}?}?,
	recipeBook: {{id:string, outputId:string, stationTypeId:string?, durationSeconds:number,
		ingredients:{{contentId:string, required:number, bag:number, storage:number?}}}}?,
	items: { Item },
	equipped: { Item },
	quickslots: { [number]: string },
	bagCapacity: number,
	weapon: { id: string, loaded: number, capacity: number }?,
	loot: { id: string, kind: string?, name: string, items: { Item }, siteId: string? }?,
	station: { id: string, definitionId: string?, name: string, light: boolean, recipeId: string, recipeName: string, jobId: string?, ready: boolean?, recipes: { Recipe }?, repairItems: { Item }? }?,
	build: Build?,
	builds: { Build }?, freeCraft: { Recipe }?, storage: { id: string, facilityId: string, definitionId: string?, items: { Item } }?,
	facility: { id: string, definitionId: string?, role: string, hp: number, battery: number?, fuel: number?, powered: boolean?, lightOn: boolean?, production: { string }? }?,
	robot: { id: string, name: string, customName: string?, storageWaitReason:string?, chargeStage:string?, chargeStationId:string?, status: string, mode: string, resourceId:string?, storageId:string?, targetId:string?, cargo:{Item}?, hp: number, energy: number, definitionId: string?, enabled: boolean? }?,
	death: { id: string, rightId: string? }?,
}

return table.freeze({})
