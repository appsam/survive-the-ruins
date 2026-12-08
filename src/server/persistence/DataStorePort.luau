--!strict

local Codec = require("./Codec")

export type Transform = (previous: unknown, attemptUnixMs: number) -> Codec.Wire?
export type Store = {
	read getFresh: (key: string) -> unknown,
	read update: (key: string, transform: Transform) -> unknown,
	read measure: (record: Codec.Wire) -> number,
}

return table.freeze({})
