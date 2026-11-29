# JA-LOCALIZATION 交接（日文介面，決策 1034）

2026-11-27，規劃4 工作串「做遊戲日文介面」，分支 `claude/project-thread-eqi1v5`。

## 做完的（第 1 張 PR）

框架：`DisplayLanguage.japanese`、`DisplayTextTemplate`（英文句子的鍵）、`TranslationTable`（一種語言一個表檔，
`Sources/GamePresentation/Translations/`）、抽字與合併工具 `tools/translations/`。App 還選不到日文。

## 做完的（第 2 張 PR，決策 1034 §6）

17 批日文都收齊合進去；語言選單有「日本語」；日本地圖站名、福岡與九州的線名、中性品牌有日文；帶數字的句子
改成依句型比對翻譯（Swift 一定選 `String` 多載，原本這些句子都是英文）。

## 還沒做的（下一個接手的串）

1. **日本 App Store 文案**（作者 11-27 交來，`/mnt/project-files/japanese-ui/store/ja-copy.md`）：和三語商店文字
   草稿放在一起（assets-2 `docs/research/STORE-COMPETITORS-2026-11-27.md`、`docs/handoff/APP-STORE-FREE.md`），
   核對說明文提到的功能與路線和遊戲現況一致（九州新幹線範圍、山陽博多—小倉要不要補），App 名稱沒有「鉄道」時
   照文件註記把關鍵字「運行」換成「鉄道」。日文介面上線（下一次 TestFlight）時一起用。
2. `switch` 英／中的幾處（路網摘要、班距、存檔摘要、新車到港、新聞，約 8 處）日文還走英文，改成 `text(英, 中)`。
3. 香港等其他地圖的線名日文仍是英文（站名有站名檔的 `ja`）。
4. 發行用的品牌（祕密 `GAME_BRAND_JSON`，作者的）可加 `"japanese": "…"`；沒有就照英文名。
5. 之後新增或改掉的句子：`python3 -I tools/translations/batches.py ja <資料夾>` 抽出還沒有日文的，給 Duet 譯，
   `merge.py` 合回（下面的指令）。

## 翻譯流程（留著給之後新句子用）

翻譯交給 Duet（作者 11-27）：4,413 句切成 17 批，放在專案共用資料夾 `japanese-ui/`（`PROMPT.md`、
`batch-01.md`…`batch-17.md`、`ids.json`、作者看的 `README.md`）。作者把 Duet 的回答交回串裡後：

```sh
python3 -I tools/translations/merge.py ja /mnt/project-files/japanese-ui/ids.json <回答檔…>
python3 -I tools/translations/extract.py --coverage ja
```

被退回的句子（`{n}` 或 `%@` 不對）列給作者請 Duet 重翻。`ids.json` 對的是 2026-11-27 的句子；之後新增或改掉的
句子用 `batches.py ja <資料夾>` 再抽一次（只列還沒有日文的）。

## 2026-11-29 補（規劃4 工作串「收 Duet 交件並核實內容」）

- 「還沒做的」第 1 項做完：日本 App Store 文案對過遊戲，定稿在 assets-2
  `duet-ultra-1129/results/02-store-ja-proofread.md` 的「核實後定稿」（作者貼進 App Store Connect）。
- **走變數查表的名稱抽不到。** `extract.py` 只抽 `text(英, 中)` 呼叫處的字面值；車種名（`TrainType.names`）、
  台灣塗裝的組名與塗裝名（`TrainPaintTaiwan`）、顏色名是先存成 `(english, chinese)` 再傳進去的，日文介面一直顯示
  英文，`--coverage ja` 也看不出來。這次補了這幾組；之後新增車種或塗裝時，日文表要跟著加一列。`merge.py` 只收
  呼叫處的鍵，這種要用它底下的 `table.py` 直接加：

  ```sh
  python3 -I - <<'PY'
  import pathlib, sys
  sys.dont_write_bytecode = True
  sys.path.insert(0, "tools/translations")
  import table
  path = pathlib.Path("Sources/GamePresentation/Translations/Japanese.swift")
  rows = table.read(path)
  rows["Large metro"] = "大型地下鉄"      # 英文鍵要和程式裡的英文一字不差
  table.write(path, rows)
  PY
  ```

- **更新說明的日文。** `WhatsNewNext/` 的每一行發版時搬進 `WhatsNew.entries`，日文照英文那一行查表
  （`WhatsNewNext/README.md`）。155 的 18 行日文這次已先放進表裡，發 155 時不用再補；發版前若改了哪一行的英文，
  表裡那一列的鍵要跟著改，不然那一行在日文介面會顯示英文。156 起的新行一樣用上面的方法加。
- 呼叫處原本還缺日文的 6 句（地圖按鈕的路線預覽、山陽新幹線、JR 西日本的資料註記、885 系、787 系）補上，
  `extract.py --coverage ja` 回到全部有日文。
