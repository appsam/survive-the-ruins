--!strict
-- Invoke only in the Client Command Bar of the unpublished isolated CONTENT05 QA place.
-- Local presentation fixture. Existing server entities and every gameplay command remain untouched.
return function()
	local run = game:GetService("RunService")
	assert(run:IsStudio() and run:IsClient() and run:IsRunning() and game.GameId == 0 and game.PlaceId == 0)
	local player = game:GetService("Players").LocalPlayer
	local root = assert(player.Character):WaitForChild("HumanoidRootPart") :: BasePart
	local group = workspace:WaitForChild("WorldView"):WaitForChild("Entities")
	local art = workspace:WaitForChild("Content05LocalArt")
	local id = "D05_LOCAL_ART_SAMPLE"
	local marker = Instance.new("Part")
	marker.Name = "BOT-01"
	marker.Size = Vector3.one * 2
	marker.Anchored, marker.CanCollide, marker.CanTouch, marker.CanQuery = true, false, false, true
	marker.LocalTransparencyModifier = 0.22
	marker:SetAttribute("EntityId", id)
	marker:SetAttribute("HP", 80)
	marker:SetAttribute("Activity", "IDLE")
	marker.Position = root.Position + root.CFrame.LookVector * 6 + root.CFrame.RightVector * 3
	marker.Parent = group
	local ok, result = pcall(function()
		local deadline = os.clock() + 15
		local found: Model? = nil
		repeat
			for _, model in art:GetChildren() do
				if model:GetAttribute("EntityId") == id then
					found = model :: Model
					break
				end
			end
			task.wait(0.05)
		until found or os.clock() > deadline
		local model = assert(found, "renderer never acquired test model")
		local path = model:GetAttribute("RenderPath")
		assert(model:GetAttribute("BindCount") == 6 and marker.LocalTransparencyModifier == 1)
		local samples = {}
		local function sample(key: string, seconds: number)
			local transforms = {}
			local deadlineAt = os.clock() + seconds
			repeat
				if model:GetAttribute("Pose") == key then
					local target = model:FindFirstChild("ArmR", true)
					if target and target:IsA("Bone") then
						table.insert(transforms, target.TransformedWorldCFrame)
					elseif target and target:IsA("Model") then
						table.insert(transforms, target:GetPivot())
					end
				end
				task.wait(0.03)
			until os.clock() >= deadlineAt
			local changes = 0
			for i = 2, #transforms do
				if not transforms[i]:FuzzyEq(transforms[i - 1], 0.0001) then
					changes += 1
				end
			end
			assert(changes > 0, key .. ": no changing joint in motion")
			samples[key] = changes
		end
		marker.Position += root.CFrame.RightVector
		sample("MOVE", 0.33)
		marker:SetAttribute("Activity", "WORKING")
		sample("WORK", 0.72)
		marker:SetAttribute("Activity", "IDLE")
		marker:SetAttribute("VisualAction", "ATTACK")
		marker:SetAttribute("ActionSequence", 1)
		sample("ATTACK", 0.53)
		marker:SetAttribute("HP", 40)
		sample("HIT", 0.34)
		marker:SetAttribute("HP", 0)
		sample("DESTROY", 0.74)
		assert(marker.CanQuery and not marker.CanCollide and not marker.CanTouch and marker:GetAttribute("HP") == 0)
		marker.Position += Vector3.xAxis * 200
		task.wait(0.45)
		assert(math.abs(marker.LocalTransparencyModifier - 0.22) < 0.001 and model.Parent == nil)
		return { path = path, joints = 6, motions = samples, restored = true, fixture = "local client marker" }
	end)
	marker:Destroy()
	if not ok then
		error(tostring(result))
	end
	return result
end
