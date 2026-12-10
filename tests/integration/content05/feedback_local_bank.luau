--!strict
-- Run from the Studio client command bar in an unpublished local Play session.
-- Select assets/source/audio/content05/district-feedback.wav.
local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsClient() and game.GameId == 0 and game.PlaceId == 0)
local studio = game:GetService("StudioService")
local sound = game:GetService("SoundService")
local file = studio:PromptImportFileAsync({"wav"})
if file and file:IsA("File") then
    assert(file.Name == "district-feedback.wav", "select the generated CONTENT-05 bank")
    local uri = file:GetTemporaryId()
    assert(string.sub(uri, 1, 10) == "rbxtemp://", "expected a Studio-local temporary URI")
    local probe = Instance.new("AudioPlayer")
    probe.Name = "Content05BankProbe"
    probe.AutoLoad = true
    probe.Asset = uri
    probe.Parent = sound
    local deadline = os.clock() + 12
    while not probe.IsReady and os.clock() < deadline do task.wait(.1) end
    local duration = probe.TimeLength
    local ready = probe.IsReady and math.abs(duration - 18.240) < .05
    probe:Destroy()
    assert(ready, ("AudioPlayer could not load the 18.240 s local bank, reported %.3f s"):format(duration))

    -- A parented callback keeps a strong Luau reference to the unparentable File.
    local holder = Instance.new("BindableFunction")
    holder.Name = "Content05LocalBank"
    holder.OnInvoke = function() return file end
    local previous = sound:FindFirstChild(holder.Name)
    holder.Parent = sound
    sound:SetAttribute("Content05AudioBank", uri)
    if previous then previous:Destroy() end
    print("[CONTENT05 AUDIO] Original bank ready for this Play session", duration, file.Size)
end
