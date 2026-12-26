# 列車曲面自動平滑（決策 2268）

`overview.jpg` 左邊是改前、右邊是改後，都是駕駛室車從斜上方看車頭：臺灣高鐵 700T、臺鐵 EMU3000、山陽新幹線 500 系、關空特急 HARUKA 281 系、高雄輕軌 Citadis。兩邊的三角形完全相同，只有光照用的法線不同。700T 是決策 2260 的新模型，面數已經高，差別小；它的「改前」是同一個模型用平面法線畫的。用 `tools/train-models/export.swift` 匯出、`tools/train-models/render.mjs --features 1` 的畫法放大畫的 Linux 預覽，不是手機畫面。做法與數字寫在 `docs/decisions/2268.md`。
