-- CLI-only structural signatures for the members read by the five engine-facing modules.
-- Never included in any Place. Not a substitute for class narrowing or content permission checks in Studio.
type Content={kind:"Content"}
type CFrame=typeof(setmetatable({Position=vector.zero},{__mul=function(_,b:any): any return b end}))
type Instance={
    Name:string, Parent:Instance?, Archivable:boolean, Size:vector, CFrame:CFrame, Transform:CFrame,
    TextureContent:Content, MeshContent:Content, Transparency:number, LocalTransparencyModifier:number,
    ColorMapContent:Content,NormalMapContent:Content,RoughnessMapContent:Content,MetalnessMapContent:Content,EmissiveMaskContent:Content,
    Anchored:boolean,CanCollide:boolean,CanTouch:boolean,CanQuery:boolean,Massless:boolean,
    GetChildren:(Instance)->{Instance},GetDescendants:(Instance)->{Instance},IsA:(Instance,string)->boolean,
    FindFirstChild:(Instance,string,boolean?)->Instance?,FindFirstChildOfClass:(Instance,string)->Instance?,
    IsDescendantOf:(Instance,Instance)->boolean,Clone:(Instance)->Instance,Destroy:(Instance)->(),
    SetAttribute:(Instance,string,number|string|boolean|vector)->(),GetAttribute:(Instance,string)->unknown,
    ScaleTo:(Instance,number)->(),PivotTo:(Instance,CFrame)->(),RigType:string,
    Image:string, MeshId:string, ImageRectSize:vector, ImageRectOffset:vector,Destroying:{Once:(any,()->())->()},
}
type ImageLabel=Instance
type SurfaceAppearance=Instance
type Model=Instance
type BasePart=Instance
type Provider={PreloadAsync:(Provider,{string}|{Instance},(string,string)->())->()}
local Instance: {new: ("ImageLabel")->ImageLabel} = (nil :: any)
type DataModel={CreatorId:number,CreatorType:{Name:string},GameId:number,PlaceId:number,
    GetService: ((DataModel,"ContentProvider")->Provider) & ((DataModel,"ReplicatedStorage")->Instance)}
type Api={Content:{none:Content,fromUri:(string)->Content},game:DataModel,
    CFrame:{Angles:(number,number,number)->CFrame,new:(vector)->CFrame},Vector3:{one:vector,new:(...number)->vector},
    Vector2:{new:(number,number)->vector},Enum:{HumanoidRigType:{R15:string},AssetFetchStatus:{Success:string}},
    task:{cancel:(thread)->(),delay:(number,()->())->thread,defer:(()->())->thread}}
local function unavailable():Api error("analysis-only") end
local api=unavailable()
local game,Content,Vector3,Vector2,CFrame,Enum,task=api.game,api.Content,api.Vector3,api.Vector2,api.CFrame,api.Enum,api.task
