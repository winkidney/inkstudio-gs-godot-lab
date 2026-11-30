# 世界奇觀箱庭 r02 · 獨立概念

2026-11-30。從 [r01 四格草圖](../r01/README.md) 展開 01 與 02，保留完整盆景和分離的氛圍背景。圖像均為內置 imagegen 輸出的 1536 × 1024 不透明 PNG，原樣存檔。兩個方向已選，單張構圖待確認。不是歷史建築復原圖，也尚未進入 CAD、建模或實機像素驗收。

| 場景 | 獨立原圖 | 美術重點 |
| --- | --- | --- |
| 01 羅馬競技場 | [PNG](01-colosseum.png) | 橢圓外圈前低後高，從缺口同時看見厚拱、幾段弧形看台和空場。晴日斜光把近側拱廊的節奏帶進場內。 |
| 02 庫庫爾坎金字塔 | [PNG](02-kukulcan.png) | 方台、層疊石階與頂殿先立住剪影，羽蛇般的三角明暗沿一片樓梯側壁下行，與石蛇頭相接。 |

02 [首稿](iterations/02-kukulcan-first.png)的三角亮面跨入相鄰階台，第二輪將它移回連續側壁。這是受光位置示意，並未證明日照角度或陰影能在實機形成。若構圖確認，先做多視圖、CAD 和逐件拆分，再用灰模驗證兩景的幾何與光向。

## 實際發送的提示詞

### 01 羅馬競技場

編輯輸入 [原圖](../r01/world-wonders-board.png)，SHA-256 `50fa39824cecf8cd224d7b87a0288626189ac5feff236a65192ac2a314ee02b8`。
原始輸出 `exec-25ffe093-3a27-473c-ac27-8a5c943100db.png`，SHA-256 `8eb567579880b4a56039c94a6046b6d6d41a6efbd0ba1c213927a5e03d1200d3`。

```text
Image 1 is the selected four-panel thumbnail board. Expand ONLY the named quadrant below into one standalone 3:2 landscape hero concept. The other three landmarks, the gutters, and the grid layout must not appear. This is a visual development image for a buildable 3D and pixel-game tabletop diorama, not a picture of a full-scale building in a landscape. Show exactly one complete tabletop model in a single orthographic or very nearly orthographic three-quarter view, looking down enough to clearly see its plan and solid depth. Keep every corner and edge of the physical base inside the frame, with comfortable margins. Background distant and atmospheric but separate from the exposed edge, never a wall of fog on top of it.

Beautiful stylized 3D game render with physically consistent opaque depth, sculpted broad bevels, crisp shape boundaries, directional cast shadows and calm connected large tonal areas. Make the major geometry and negative spaces hold at 450 × 310, with details only where they change the structure. No baked pixelation, tiny masonry noise, all-over carved fine details, ray bloom, glare, shallow depth of field, crowds, lettering, diagrams, border or labels.

Expand the TOP LEFT quadrant only: the Colosseum in Rome, golden limestone under a clear late-day sun. Keep the recognizable broad ELlIPTICAL footprint and the asymmetrical ruin with the tallest surviving sweep at the back, as in the reference. The back has three large stepped levels of round arch openings, topped by a visible solid attic with a few silent square vents. Use a deliberately reduced number of thick repeated arch bays so each opening and stone pier still reads at small sizes. Real tunnel depth, not holes drawn onto a surface. Break the outer rings and lower their height along the near arc. The front center opens just enough to reveal an unbroken shallow ochre ellipse of arena floor, a broad arc of rising stone seating, and the cross-sections of the vaulted galleries at the breaks. Keep low one-tier exterior bays on either side of this near opening, not an unrecognizable semicircular theater. Use sparse big sculpted broken edges, no scattered rubble piles. The whole elliptical stone foundation is a low cutaway with no circular frame or display stand.

Sculpt the architecture with warm golden west light from camera left, cool lavender shadow inside true arch tunnels and a pale warm arena floor. A compact rhythm of a few cast arch-shaped light patches from the surviving near-side arches falls inward on the quiet floor, aligned to a single low sun. Do not add painted patches, sharp spotlights or god rays. The camera looks across the near missing sector at roughly 36 degrees down, off-axis enough to distinctly see vault depth and both seat and arcade curves. In the low-contrast plum dusk backdrop, only faint low Roman ridge silhouettes, no nearby buildings. Clear hierarchy of full oval, stepped ruined rim, open dark vaults and the inviting gap into the arena. Rich atmosphere without ornate microdetail.
```

### 02 庫庫爾坎金字塔 · 首稿

編輯輸入 [原圖](../r01/world-wonders-board.png)，SHA-256 `50fa39824cecf8cd224d7b87a0288626189ac5feff236a65192ac2a314ee02b8`。
原始輸出 `exec-4e6b0d72-8774-4d75-bd01-a440911f9b6e.png`，SHA-256 `bbeac0a469a99ed9b9f324a3cbb154e0c74952bb184b1354fad2c5d7d7254207`。

```text
Image 1 is the selected four-panel thumbnail board. Expand ONLY the named quadrant below into one standalone 3:2 landscape hero concept. The other three landmarks, the gutters, and the grid layout must not appear. This is a visual development image for a buildable 3D and pixel-game tabletop diorama, not a picture of a full-scale building in a landscape. Show exactly one complete tabletop model in a single orthographic or very nearly orthographic three-quarter view, looking down enough to clearly see its plan and solid depth. Keep every corner and edge of the physical base inside the frame, with comfortable margins. Background distant and atmospheric but separate from the exposed edge, never a wall of fog on top of it.

Beautiful stylized 3D game render with physically consistent opaque depth, sculpted broad bevels, crisp shape boundaries, directional cast shadows and calm connected large tonal areas. Make the major geometry and negative spaces hold at 450 × 310, with details only where they change the structure. No baked pixelation, tiny masonry noise, all-over carved fine details, ray bloom, glare, shallow depth of field, crowds, lettering, diagrams, border or labels.

Expand the TOP RIGHT quadrant only: Temple of Kukulcan (El Castillo) at Chichen Itza. Keep its specific strong square plan, exactly nine recessed, wide sloped stone terrace bands, steep straight central stairs on the visibly northern and western faces, and the small square stone sanctuary crowning the pyramid. No added obelisks, trees or columns on the base. Turn the 3/4 camera to face the northwest corner, about 30–35 degrees down so the front north stair and the width of its western outer balustrade face are clear, plus enough of the western side to see the nine levels running across. The stair, sloped terraces and temple hide no disconnected forms. Give the solid stair balustrade a simple broad continuous inclined side with a sculpted block-profile serpent head at the foot. Preserve the familiar head and stair relation without literal serpents. Broad horizontal tread shadows and subdued repeating joints, no high-frequency texture. The stage is one thin square cut of dry limestone ground and a little yellow-green grassy margin.

The characteristic feature is the sunlight-and-shadow suggestion of a descending feathered serpent. A single low real sun from the WEST lets the stepped northwest terraces cast a sequence of distinct connected dark and honey-lit triangles across the ONE wide planar outer side of the northern stair's west balustrade, with the sequence meeting the stone head at the bottom. Confine the zigzag to that wall of the stair; do not distribute white marks across the main terraces, draw a decal, add a glowing snake, or light up the head independently. The effect is inspired by the real landmark and shown at a readable conceptual scale. Broad honey limestone warm planes against deep indigo-brown tier shadows. Beyond the complete little stage is only a low cool dark teal Yucatan ridge or canopy silhouette and quiet amber evening sky, no readable individual foliage. The bold mass and diagonals should stay beautiful even with the light effect disabled.
```

### 02 庫庫爾坎金字塔 · 側壁光影修正

編輯輸入 [原圖](iterations/02-kukulcan-first.png)，SHA-256 `bbeac0a469a99ed9b9f324a3cbb154e0c74952bb184b1354fad2c5d7d7254207`。
原始輸出 `exec-ee49dea4-7eca-4c5a-b0e5-4c180176a8f9.png`，SHA-256 `330f3f174aa0250b7a977ec5345219e14708c0c518bc28521c4b035edcb2dcfb`。

```text
Precisely edit Image 1, the standalone 3:2 Temple of Kukulcan diorama. Retain the full framing, grass-and-stone square plinth, camera, golden light and cool jungle backdrop, the shape of the sanctuary and stair positions, broad nine terraced masses, and the serpent head beside the foot of the main foreground stair. Keep the sculptural architectural render. Change just ONE detail: correct where the little chain of triangular sunlight appears.

In the original the large gold triangles spill sideways onto the horizontal stepped masses to the RIGHT of the main staircase. Completely remove those triangle shapes from the neighboring tier faces and treads; restore those tier faces to plain even broad light and shadow. Use the continuous diagonal side of the stone balustrade immediately to the right of the large dark central staircase in image space as the sole receiving surface. Give that thick diagonal stone stair cheek one clean continuous flat outward-facing surface from sanctuary to serpent head, wide enough in the view to read. If its face needs a little more width, create only a narrow setback between it and the adjacent mass, without moving the stair or adding any new stair. Make about seven much smaller alternating honey-sunlit and shaded triangular patches track down WITHIN that single planar stone cheek, all cut off at its edges. The small wedges are a believable pattern of sunlight and cast shadow on solid opaque masonry, matching the rest of the picture; not self emission or paint. The bottom wedge aligns with the sculpture already at the foot. Terrain and terrace shadows retain their own broad quiet horizontal pattern. Prioritize keeping this light visibly local to the stair cheek; there must be NO triangle on the terraces. No new decoration, objects or text. Show one finished landscape image.
```
