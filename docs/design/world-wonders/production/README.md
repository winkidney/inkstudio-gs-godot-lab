# 世界奇觀 · 生產與質檢

凍結輸入為 [r02 的兩張單景構圖](../concepts/r02/README.md)。沿用完整的盆景底座和獨立遠景。尺寸是箱庭的裝配基準，不是文物測繪。完整 CAD 與擷取資料在 `records/world-wonders/`。

[s16 實拍日照循環](evidence/s16-sun.webp) · [s17 現行驗收與成片](W02-A02/README.md) · [原始調教記錄](TUNING.md) · [原始量測](evidence/quality.json)

| 場景 | 可編輯裝配 | 設計圖 | 完整逐件包 |
| --- | --- | --- | --- |
| **s16 羅馬競技場** · W01-A01 | [Blender](W01-A01/W01-A01.blend) | [多視圖](W01-A01/multiview.svg) · [總拆件](W01-A01/exploded.svg) · [清單](W01-A01/manifest.json) | [索引](../../../../records/world-wonders/cad/W01-A01/index.html) · [ZIP](../../../../records/world-wonders/W01-A01-cad.zip) |
| **s17 庫庫爾坎金字塔** · W02-A02 | [Blender](W02-A02/W02-A02.blend) | [多視圖](W02-A02/multiview.svg) · [總拆件](W02-A02/exploded.svg) · [清單](W02-A02/manifest.json) | [索引](../../../../records/world-wonders/final-s17/cad/W02-A02/index.html) · [ZIP](../../../../records/world-wonders/final-s17/W02-A02-cad.zip) |

每個實體對象的索引包含五向圖、組裝、投影及拆件 DXF。每件另有三視圖、獨立 DXF、裝配座標和逆拆偏移。DXF 使用 mm，Blender 使用 m。陰影輸入來自同一裝配的實際三角面。遠景不參與投影。

## 查看

```sh
godot --path godot -- --only s16,s17 --still
```

方向鍵切換，拖曳環繞，P 切換像素後處理，R 切換 Native 與 GDGS。一般瀏覽中 Native 每個 30 Hz tick 用三角面算直射光的遮擋，8 秒回到起相。GDGS 顯示第 0 tick 的定格。s17 的成片另用春分實際太陽軌跡，不沿用瀏覽循環。s17 的 `--no-fx` 固定在 W02-A02 的 16:58，保留靜態直射光。`--wonder-no-sun` 是關閉直射光的質檢開關。

## 按順序重建

CAD 使用 Python 3.12、NumPy、Shapely 2.1、ezdxf 1.4.3。W02-A02 用 Blender 5.3.0 重開驗證，對拍用鎖定的 Ink 與 Godot 4.7.2 Forward+。W02-A01 舊版只留在 Git 與 `records/`。

```sh
python3 -B tools/wonders_cad.py s16
python3 -B tools/wonders_cad.py s17
blender -b --factory-startup --disable-autoexec -noaudio --python-exit-code 7 --python tools/wonders_model.py -- s16
blender -b --factory-startup --disable-autoexec -noaudio --python-exit-code 7 --python tools/wonders_model.py -- s17
blender -b --factory-startup --disable-autoexec -noaudio records/world-wonders/model/W01-A01/W01-A01.blend --python-exit-code 7 --python tools/wonders_model.py -- s16 --verify
blender -b --factory-startup --disable-autoexec -noaudio records/world-wonders/final-s17/model/W02-A02/W02-A02.blend --python-exit-code 7 --python tools/wonders_model.py -- s17 --verify
node tests/check_wonders_sun.cjs records/world-wonders/final-s17/geometry.json
node tools/export-ply.cjs scenes/rome-colosseum.js godot/assets/s16
node tools/export-ply.cjs scenes/kukulcan.js godot/assets/s17
godot --headless --path godot --import
```

模型腳本先核對當前 CAD 的雜湊及 DXF 回讀結果，並用灰模射線找可見的展示光位。回讀按編號重建世界座標和拓撲。Splat 表面和遮擋樹均從 Blender 評估網格生成，輸入不含概念圖像素、影片或逐幀光照遮罩。

## 復測

以下從專案根目錄執行。Godot 需要實際 Forward+ 裝置及圖形會話。Linux 可用 `xvfb-run` 建立隔離視窗。以下的 `--still` 僅停止自動運鏡，不凍結日照。

```sh
run="$(mktemp -d "$PWD/records/world-wonders/retest.XXXXXX")"
godot --path godot -- --only s16,s17 --capture "$run/native" --views
godot --path godot -- --only s16,s17 --capture "$run/unlit" --wonder-no-sun
godot --path godot -- --only s16,s17 --capture "$run/gdgs" --renderer gdgs
node tools/ink-views.cjs "$run/native/views.json" "$run/ink-views"
python3 -I -B tools/compare.py "$run/native" "$run/compare" --only s16,s17 --view-refs "$run/ink-views" --threshold .95 --view-threshold .95
python3 -I -B tests/render_wonders_cycles.py "$run/cycles" --jobs 8
for scene in s16 s17; do
  godot --path godot -- --only "$scene" --frames "$run/cycles/$scene/ink/manifest.json" "$run/cycles/$scene/godot"
  python3 -I -B tools/sidebyside.py "$run/cycles/$scene/ink" "$run/cycles/$scene/godot" "$run/cycles/$scene/compare" --threshold .95
done
godot --path godot -- --selftest
godot --disable-vsync --path godot -- --only s16,s17 --still --bench "$run/bench.json"
```

舊景用 `--only s01,s02,s03,s04,s05,s06,s07,s08,s09,s10,s11,s12,s13,s14,s15` 擷取四機位到 `$run/legacy`，再同樣用 `ink-views.cjs` 重拍到 `$run/legacy-ink`，以 `compare.py --threshold .95 --view-threshold .95` 寫入 `$run/legacy-compare`。最後執行下列指令彙整裝配、光路、逐幀與實機資料。

```sh
python3 -I -B tests/check_wonders_evidence.py "$run" --out "$run/quality.json"
```

`match32` 僅衡量 Ink/Godot 同機位、同時點的渲染一致性。美術圖、CAD 和實機畫面各自保留，沒有用對拍分數宣稱與概念圖一比一相同。
