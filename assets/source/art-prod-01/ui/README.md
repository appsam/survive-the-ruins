# Industrial Survival · ART-PROD-01D

`render-manifest.json` pins each C-authored Blender original, game export and transparent render. The product team supplied dedicated icon renders for MAT-01, MAT-03 and TOOL-07. The other nine tiles use the team's quarter-view model renders. All twelve are original Survive the Ruins assets. The research boards do not supply runtime pixels.

Run from the repository root with the C handoff directory as the source. The resulting 576 × 432 RGBA atlas contains twelve 144 × 144 tiles. One EditableImage is shared by their ImageLabels. Devices unable to allocate it use the existing item-art fallback.

```sh
python3 assets/source/art-prod-01/ui/package_icons.py assets/source/art-prod-01/ui/render-manifest.json "$PRODUCT_ASSETS" src/client/art/ProductIcons.rbxmx
python3 tests/integration/art_prod_01d/check_icons.py "$PRODUCT_PLACE" --product "$PRODUCT_ASSETS"
```

`console.svg` is the D-authored metal case. It has four recessed fasteners, folded edges and an amber registration mark. The central area stretches separately from the case corners at runtime. Rebuild it with `python3 assets/source/art-prod-01/ui/package_icons.py --console`. This rasterizes it with librsvg and packages it as CASING-01. All images are local to the Place.

### In-world meshes

FAC-01, FAC-17, FAC-20, FAC-21 and BOT-01 use C's game geometry. For these five assets the local renderer samples the source BaseColor across each triangle and embeds face colours at both LODs. Normal, ORM and emissive texture maps remain in the author files. Desktop High selects LOD0. Mobile selects LOD1. The existing cache bounds, animation bindings and low-memory fallback still apply. See `product-meshes.json` for each input hash, bounds, rig and triangle count. Regenerate the handoff in a temporary folder using `package_product_meshes.py --art-c "$PRODUCT_ASSETS" --repo "$D_CHECKOUT" --out "$OUTPUT"`.
