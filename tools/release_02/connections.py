"""No new UI or network requests. Listeners belong to the currently mounted tree."""
def apply(nodes,once):
    c=nodes['Camera']
    once(c,'Input.InputChanged:Connect(function(i,processed)','local wheel=Input.InputChanged:Connect(function(i,processed)')
    once(c,'Input.TouchPinch:Connect(function(_,scale,_,state,processed)','local pinch=Input.TouchPinch:Connect(function(_,scale,_,state,processed)')
    once(c,'Run:BindToRenderStep("STRQuarterView",','local wanted:{[BasePart]:boolean}={}\nRun:BindToRenderStep("STRQuarterView",')
    once(c,'\tlocal wanted={}\n\tfor _,p in roof','\ttable.clear(wanted)\n\tfor _,p in roof')
    once(c,'\trestore(wanted)\nend)','\trestore(wanted)\n\ttable.clear(wanted)\nend)')
    once(c,'\tRun:UnbindFromRenderStep("STRQuarterView")','\twheel:Disconnect();pinch:Disconnect()\n\tRun:UnbindFromRenderStep("STRQuarterView")')
    once(c,'\tcamera.CameraType=Enum.CameraType.Scriptable\n\tcamera.Focus=CFrame.new(at)\n\tcamera.CFrame=CFrame.lookAt(at+eye*distance,at)',
        '''    local goal=CFrame.lookAt(at+eye*distance,at)
    local focusFrame=CFrame.new(at)
    if camera.CameraType~=Enum.CameraType.Scriptable then camera.CameraType=Enum.CameraType.Scriptable end
    if camera.Focus~=focusFrame then camera.Focus=focusFrame end
    if camera.CFrame~=goal then camera.CFrame=goal end''')
    e=nodes['Effects']
    once(e,'local function watchUi(obj: Instance)', '''local clicks:{[Instance]:RBXScriptConnection}={}
local function unwatchUi(obj: Instance)
    local conn=clicks[obj]
    if conn then conn:Disconnect();clicks[obj]=nil end
end
local function watchUi(obj: Instance)''')
    once(e,'    obj.Activated:Connect(function()','    if clicks[obj] then return end\n    clicks[obj]=obj.Activated:Connect(function()')
    once(e,'hud.DescendantAdded:Connect(watchUi)','local added=hud.DescendantAdded:Connect(watchUi)\nlocal removed=hud.DescendantRemoving:Connect(unwatchUi)')
    once(e,'local function watchCharacter(character: Model)','''local healthLink:RBXScriptConnection?=nil
local stopped=false
local function watchCharacter(character: Model)''')
    once(e,'    local last=hum.Health\n    hum.HealthChanged:Connect(function(hp)','''    if stopped or player.Character~=character then return end
    if healthLink then healthLink:Disconnect() end
    local last=hum.Health
    healthLink=hum.HealthChanged:Connect(function(hp)''')
    once(e,'player.CharacterAdded:Connect(watchCharacter)','local characterLink=player.CharacterAdded:Connect(watchCharacter)')
    once(e,'RunService.Heartbeat:Connect(function(dt)','local ambientLink=RunService.Heartbeat:Connect(function(dt)')
    once(e,'    listenerAnchor.CFrame = CFrame.new(subject.Position)*camera.CFrame.Rotation',
         '''    local goal = CFrame.new(subject.Position)*camera.CFrame.Rotation
    if listenerAnchor.CFrame~=goal then listenerAnchor.CFrame=goal end''')
    once(e,'script.Destroying:Connect(function()\n    visuals:Destroy()', '''script.Destroying:Connect(function()
    stopped=true
    added:Disconnect();removed:Disconnect()
    characterLink:Disconnect();ambientLink:Disconnect()
    if healthLink then healthLink:Disconnect() end
    for obj in clicks do unwatchUi(obj) end
    visuals:Destroy()''')
