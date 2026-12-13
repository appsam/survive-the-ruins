--!strict
-- Small toolkit shared by the field strip, inventory and recipe index.
local S:any={}
local rgb=Color3.fromRGB
S.ink=rgb(14,27,30)
S.panel=rgb(20,38,40)
S.muted=rgb(37,58,57)
S.steel=rgb(49,76,71)
S.paper=rgb(249,243,218)
S.sand=rgb(199,211,193)
S.sea=rgb(135,224,195)
S.amber=rgb(255,198,102)
S.red=rgb(255,144,118)
S.raised=rgb(27,49,49)
S.edge=rgb(104,146,133)
local size,off=UDim2.new,UDim2.fromOffset
function S.round(node:any,r:number)
    local shape=Instance.new("UICorner")
    shape.CornerRadius=UDim.new(0,r)
    shape.Parent=node
end
function S.line(node:any,color:Color3,alpha:number?)
    local edge=Instance.new("UIStroke")
    edge.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
    edge.Transparency=alpha or .36
    edge.Color=color
    edge.Parent=node
    return edge
end
function S.box(parent:any,key:string,xy:UDim2,wh:UDim2,color:Color3?,r:number?)
    local p=Instance.new("Frame")
    p.Name=key
    p.BorderSizePixel=0
    p.Size=wh
    p.Position=xy
    p.BackgroundColor3=color or S.ink
    p.BackgroundTransparency=if color then 0 else 1
    if r then S.round(p,r) end
    p.Parent=parent
    return p
end
function S.text(parent:any,key:string,text:string,xy:UDim2,wh:UDim2,px:number,color:Color3?,center:boolean?,wrap:boolean?)
    local p=Instance.new("TextLabel")
    p.Name=key
    p.BorderSizePixel=0
    p.Size=wh
    p.Position=xy
    p.BackgroundTransparency=1
    p.Font=Enum.Font.GothamMedium
    p.TextXAlignment=if center then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
    p.TextColor3=color or S.paper
    p.Text=text
    p.TextSize=px
    p.TextWrapped=wrap==true
    p.TextTruncate=Enum.TextTruncate.AtEnd
    p.Parent=parent
    return p
end
function S.button(parent:any,key:string,text:string,xy:UDim2,wh:UDim2,color:Color3?,ink:Color3?,tap:any)
    local b=Instance.new("TextButton")
    b.Name=key
    b.Size=wh
    b.Position=xy
    b.Text=""
    b.AutoButtonColor=tap~=nil
    b.Font=Enum.Font.GothamBold
    b.BackgroundColor3=color or S.muted
    b.BorderSizePixel=0
    b.Active=true
    b.Selectable=tap~=nil
    S.round(b,6)
    if text~="" then
        local face=S.text(b,"Label",text,off(4,1),size(1,-8,1,-2),14,ink or S.paper,true)
        face.Font=Enum.Font.GothamBold
        face.TextScaled=true
        face.TextTruncate=Enum.TextTruncate.None
        local cap=Instance.new("UITextSizeConstraint")
        cap.MinTextSize=9
        cap.MaxTextSize=14
        cap.Parent=face
    end
    if tap then b.Activated:Connect(function() if b:IsDescendantOf(game) then tap() end end) end
    b.Parent=parent
    return b
end
function S.scroll(parent:any,key:string,xy:UDim2,wh:UDim2)
    local sc=Instance.new("ScrollingFrame")
    sc.Name=key
    sc.BackgroundTransparency=1
    sc.Position=xy
    sc.Size=wh
    sc.BorderSizePixel=0
    sc.ScrollingDirection=Enum.ScrollingDirection.Y
    sc.ScrollBarThickness=3
    sc.ScrollBarImageColor3=S.sea
    sc.CanvasSize=UDim2.fromOffset(0,0)
    sc.ElasticBehavior=Enum.ElasticBehavior.Never
    sc.ClipsDescendants=true
    sc.Parent=parent
    return sc
end
function S.key(parent:any,t:string,x:number,y:number,w:number,h:number,tint:Color3)
    local f=S.box(parent,"Key",off(x,y),off(w,h),tint,4)
    local l=S.text(f,"Label",t,off(0,0),size(1,0,1,0),12,S.ink,true)
    l.Font=Enum.Font.GothamBold
    return f
end
function S.art(api:any,parent:any,id:string,x:number,y:number,n:number)
    local a=S.box(parent,"Face",off(x,y),off(n,n),nil)
    a.ClipsDescendants=true
    api.art(a,id,size(1,0,1,0),off(0,0))
    return a
end
function S.time(sec:number)
    return string.format("%d:%02d",math.floor(sec/60),math.floor(sec%60))
end
return table.freeze(S)
