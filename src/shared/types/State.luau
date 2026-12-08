--!strict

export type RunStatus = "ACTIVE" | "DEAD_PENDING"
export type JobStatus = "EMPTY" | "RUNNING" | "WAIT_POWER" | "READY" | "CLAIMED"
export type FacilityStatus = "DEPLOYED" | "DESTROYED"
export type EquipmentStatus = "READY" | "BROKEN" | "IN_REPAIR"
export type ResourceStatus = "AVAILABLE" | "DEPLETED_WITH_REMAINDER" | "EMPTY_WAIT_TIMER" | "WAIT_CLEARANCE"
export type BarrierStatus = "LOCKED" | "WORKING" | "REGEN_DELAY" | "REGEN" | "OPEN"
export type RobotLocation = "CARRIED" | "STORED" | "JOB_OUTPUT" | "DEPLOYED" | "DESTROYED"
export type RobotActivity = "IDLE" | "MOVING" | "WORKING" | "DELIVERING" | "WAIT_RESOURCE" | "WAIT_STORAGE" | "NO_PATH"
	| "MANUAL_STOP" | "RETURN_CHARGE" | "QUEUE_CHARGE" | "CHARGING" | "LOW_ENERGY" | "DEPLETED"
export type PowerStatus = "NO_POWER" | "FULL_STORAGE" | "FUEL_EMPTY"
export type BossStatus = "LOCKED" | "AVAILABLE" | "ENGAGED" | "DEFEATED_WAIT" | "WAIT_ARENA_EMPTY"
export type Position = { number }
export type EquipSlot = "ARMOR" | "SHOE" | "BAG"

return table.freeze({})
