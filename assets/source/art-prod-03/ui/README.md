# Field plate item renders

The FieldPlates atlas supplies inventory, equipment, quickslots, loot, recipes, facility and shop images through the client's shared artIn function. It contains all 137 canonical definitions and 28 additional authored presentation models. No external graphics or asset IDs are required.

All 165 silhouettes were rendered from project-owned meshes. The twelve C02 substitutions use the exact LOD0 digests in assets/source/art-prod-02/ui/render-manifest.json. The remaining 153 use the GLB exports of assets/source/skin/content05/FieldLibrary.blend. render-sources.json records the input and SHA-256 for each item.

The orthographic booth uses a transparent background, a warm key, cool rim, soft fill and AgX. D05 materials retain their original swatches with procedural rough surface variation, metal reflectance and edge highlights. After rendering, the packer centers each visible alpha contour and normalizes its longest edge to approximately 84% of a 128-pixel square. All three pages share this treatment. The avatar and world meshes remain unchanged.

In Roblox the first request for an item loads its page. Compressed Base64 chunks carry an explicit zstd frame content size. The client requests a shared EditableImage for each page on demand. A full 128px tile set uses 10.5 MiB for the three decoded pages, excluding temporary buffers and Roblox overhead. Desktop first requests that resolution and touch-only devices start at 64px. On allocation refusal the loader tries smaller pages down to 16px tiles and rescales each tile’s sampling rectangle. If every allocation fails, it displays the same render with a cached low-resolution colour mosaic. A malformed packet or decode error sets Page.Failure and falls through to the existing model preview.

To regenerate with Blender 5.2, ffmpeg and zstd, run from the repository root. C_PRODUCT must contain the approved C02 game/LOD0 files.

```sh
blender -b -t 4 -P assets/source/art-prod-03/ui/render_tiles.py -- "$PWD" "$C_PRODUCT" "$OUTPUT"
python3 assets/source/art-prod-03/ui/pack_tiles.py "$OUTPUT" src/client/art/FieldPlates.rbxmx
cp "$OUTPUT/render-sources.json" assets/source/art-prod-03/ui/render-sources.json
python3 tests/integration/art_prod_03d/check_field_plates.py src/client/art/FieldPlates.rbxmx
```
