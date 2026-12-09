--!strict

local PathfindingService = game:GetService("PathfindingService")

local function compute(from: Vector3, to: Vector3, robot: boolean): (Enum.PathStatus, { PathWaypoint })
	local path = PathfindingService:CreatePath({
		AgentRadius = if robot then 3 else 2,
		AgentHeight = 5,
		AgentCanJump = not robot,
		WaypointSpacing = 8,
	})
	local offset = Vector3.new(0, 2, 0)
	path:ComputeAsync(from + offset, to + offset)
	local status, points = path.Status, path:GetWaypoints()
	path:Destroy()
	return status, points
end

return compute
