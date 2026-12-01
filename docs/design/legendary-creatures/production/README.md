# 傳奇生物箱庭 · 量產與驗收

從使用者選定的 [r01](../concepts/r01/README.md) 展開，[概念四視](../concepts/r02/README.md)用來定造型。尺寸以 CAD 和 Blender 回裝為準。本次製作 03、05、07 三景。

| 選稿 | Godot | 實拍 | 可編輯模型與全套拆件 |
| --- | --- | --- | --- |
| 03 銜日鯤 | s19 | [四視角](L03-A01/views.webp) · [動作循環](L03-A01/motion.webp) | [Blender](L03-A01/L03-A01.blend) · [CAD](L03-A01/L03-A01-cad.zip) · [驗收](L03-A01/delivery.json) |
| 05 守窯龍 | s20 | [四視角](L05-A01/views.webp) · [動作循環](L05-A01/motion.webp) | [Blender](L05-A01/L05-A01.blend) · [CAD](L05-A01/L05-A01-cad.zip) · [驗收](L05-A01/delivery.json) |
| 07 織月蛛 | s21 | [四視角](L07-A01/views.webp) · [動作循環](L07-A01/motion.webp) | [Blender](L07-A01/L07-A01.blend) · [CAD](L07-A01/L07-A01-cad.zip) · [驗收](L07-A01/delivery.json) |

四視圖按主、側、背、俯排列。ZIP 內的索引包含總裝、各物件五向與拆件圖、逐件三視、毫米制 DXF 和回裝座標。Blender 裝配保留同一套零件 ID。

## 實測

| 選稿 | 實體件 / DXF | 四機位最低 match32 | 241 幀最低 match32 | 平均 FPS |
| --- | ---: | ---: | ---: | ---: |
| 03 銜日鯤 | 61 / 88 | 0.996473 | 0.996244 | 78.75 |
| 05 守窯龍 | 174 / 207 | 0.997262 | 0.997742 | 69.66 |
| 07 織月蛛 | 112 / 160 | 0.997978 | 0.997728 | 70.90 |

455 份 DXF 逐份回讀無錯，Blender 重新打開時零件座標差不超過 0.000513 mm。各景的循環首尾及關閉動作對照逐像素一致。效能分開測量，每景在 RTX 4070 SUPER 的 900 × 620 Forward+ 視窗記錄 900 幀。

## 造型與動作調整

- **03** 初版鯤尾有一側幾乎只看見薄邊。調整近側尾葉的截面、保持兩葉分開並重出 CAD。鯤離斷崖有實際淨空，前後滑翔、起伏和尾鰭擺動用固定時鐘求值。落日屬相機可轉動的背景層，角色用自身輪廓遮住它，雲團留在谷底。
- **05** 把平直的胸甲改成沿頸腹附著的片件，抬高遠側翼的輪廓，降低遮住窯口的尾節。52 條前向探針首先打到炭床。窯內直射與窯口散射分別用封閉零件遮擋測試，呼吸控制炭火亮度和受光處暖色。它是以靜止 CAD 求出的遮擋權重，沒有把每幀光色或動作預烘成影像。
- **07** 兩個落足點原被背側岩肩埋住。改岩肩上緣，八隻足尖和六個絲弦錨點都回查到對應岩面。頭胸和月石腹抬起時，腿從足端往足根逐步抬升，三根弦只改中段弧垂。足點和錨點固定，不把這個可重播動作稱為全自由繩索物理。

## 查看與重做

從倉庫根目錄執行。Native 可看到動作，GDGS 保留靜態裝配對照。`--no-fx` 回到每景的起相。

```sh
godot --path godot -- --only s19,s20,s21 --still
```

製作腳本為 `tools/legendary_cad.py`、`tools/legendary_model.py`、`tools/export-all.sh`。本輪使用 Python 3、NumPy、Shapely ≥2.1、ezdxf、Blender 5.3.0 和 Godot 4.7.2 Forward+。先出 CAD，通過回讀才允許建 Blender，之後用 `--verify` 復開同名裝配比對每件座標。

`tools/ink-frames.cjs` 在 30 Hz 產生一個週期的參考。Godot 的 `--frames` 讀同場景、種子、tick 排程，自行算相機和動作。`tools/sidebyside.py` 比對視角與畫素，`tests/check_legendary.py` 再對原圖、CAD、Blender、執行時列索引、機位邊界、首尾與特效開關做驗收。原始實拍、調整前版本和效能取樣留在 `records/legendary-creatures/`。分數衡量兩種渲染的一致性，不是概念圖片的復刻程度。
