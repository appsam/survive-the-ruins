-- Analysis-only lexical environment for the frozen HeroSurface04 ModuleScript.
-- Bare Luau has no DataModel. Fail immediately if this view is executed.
type Instance = {
    Name: string,
    Parent: Instance?,
    GetChildren: (Instance) -> {Instance},
    FindFirstChild: (Instance, string, boolean?) -> Instance?,
    Destroy: (Instance) -> (),
}
type StringValue = Instance & {Value: string}
type Vector2Value = {X: number, Y: number}
-- The source uses only construction, subtraction and dictionary keys on Vector3.
type Vector3Value = vector
type Frame = {ToObjectSpace: (Frame, Frame) -> Frame}
type ColorValue = {R: number, G: number, B: number}
type Bone = Instance & {CFrame: Frame}
type EditableImage = {
    Destroy: (EditableImage) -> (),
    read Size: Vector2Value,
    WritePixelsBuffer: (EditableImage, Vector2Value, Vector2Value, buffer) -> (),
}
type BoneProperties = {Name: string, Virtual: boolean, CFrame: Frame, ParentId: number?}
type EditableMesh = {
    Destroy: (EditableMesh) -> (),
    AddBone: (EditableMesh, BoneProperties) -> number,
    AddVertex: (EditableMesh, Vector3Value) -> number,
    SetVertexBones: (EditableMesh, number, {number}) -> (),
    SetVertexBoneWeights: (EditableMesh, number, {number}) -> (),
    AddNormal: (EditableMesh, Vector3Value) -> number,
    AddUV: (EditableMesh, Vector2Value) -> number,
    AddTriangle: (EditableMesh, number, number, number) -> number,
    SetFaceNormals: (EditableMesh, number, {number}) -> (),
    SetFaceUVs: (EditableMesh, number, {number}) -> (),
}
type SurfaceAppearance = Instance & {
    EmissiveStrength: number,
    Clone: (SurfaceAppearance) -> SurfaceAppearance,
}
type MeshPart = Instance & {
    Color: ColorValue, Anchored: boolean, Massless: boolean,
    CanQuery: boolean, CanTouch: boolean, CanCollide: boolean, CastShadow: boolean,
    CFrame: Frame, SetAttribute: (Instance, string, string | number | boolean) -> (),
}
-- Distinct opaque types model the consumed portions of Content and Enum.CreateContentResult.
type EngineContent = { __content: "Content" }
type CreateResult = { __enum: "CreateContentResult", Name: string }
type AssetsPort = {
    CreateEditableImage: (AssetsPort, {Size: Vector2Value}) -> EditableImage?,
    CreateSurfaceAppearanceAsync: (AssetsPort, {[string]: EngineContent}) -> SurfaceAppearance,
    CreateEditableMesh: (AssetsPort) -> EditableMesh?,
    CreateDataModelContentAsync: (AssetsPort, EngineContent) -> (CreateResult, EngineContent),
    CreateMeshPartAsync: (AssetsPort, EngineContent) -> MeshPart,
}
type EncodingPort = {Base64Decode: (EncodingPort, buffer) -> buffer}
type DataModelPort = {GetService: ((DataModelPort, "AssetService") -> AssetsPort)
    & ((DataModelPort, "EncodingService") -> EncodingPort)}
type Connection = {Disconnect: (Connection) -> ()}
type DestroySignal = {Once: (DestroySignal, () -> ()) -> Connection}
type Engine = {
    game: DataModelPort,
    script: {Maps: Instance, Models: Instance, Destroying: DestroySignal},
    task: {wait: () -> number},
    Vector2: {new: (number, number) -> Vector2Value, zero: Vector2Value},
    Vector3: {new: (number, number, number) -> Vector3Value},
    CFrame: {new: (Vector3Value) -> Frame},
    Color3: {new: (number, number, number) -> ColorValue},
    Instance: {new: ("Bone") -> Bone},
    Content: {fromObject: (EditableMesh | EditableImage) -> EngineContent},
    Enum: {CreateContentResult: {Success: CreateResult}},
}
local function bareRunnerBoundary(): Engine
    error("HeroSurface04 requires the Roblox engine")
end
local engine = bareRunnerBoundary()
local game, script, task = engine.game, engine.script, engine.task
local Vector2, Vector3, CFrame = engine.Vector2, engine.Vector3, engine.CFrame
local Color3, Instance, Content, Enum = engine.Color3, engine.Instance, engine.Content, engine.Enum
