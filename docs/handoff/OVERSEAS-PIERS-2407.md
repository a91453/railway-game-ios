# OVERSEAS-PIERS-2407：高架橋墩避開下層軌道，海外四處鐵路立交（決策 2407）

## 進度

- 做到哪：iOS 與 Android 的橋墩規則、測試、決策、更新小卡都寫好，Draft PR #4505 已開；上下文壓縮滿 2 次，照規定停手，不再加新內容。
- 驗證：見 `docs/decisions/2407.md` 第 7 節（VERIFIED／UNVERIFIED）。
- 下一步：等 CI 全綠與總控審合。

## 工單

- 派工簡報 #373，分支 `claude/project-thread-aiyczz`，認領在工作登記 #3733。
- 存檔版本、golden schema、`GameCore` 不動。`Android/` 只改一項測試裡的檔案雜湊。

## 還留下什麼

1. **新大阪的梁底離御堂筋線軌面約 4.4 m**，不到一般電化鐵路的 5.5 m。第三軌的車過得去；要再高得改 `GameCore` 的 8 m 規則。
2. **還沒買的台灣真實軌道**會畫出來，但橋墩只避開公司自己的軌道。
3. **單軌支柱與 Android 的一般橋墩**仍不避開馬路。
4. **沒有看過或量過的**：實機畫面、京橋與西九條與 Android 的預覽圖、平地地形的四個地點。

## 踩到的

- 簡報寫「上下層同高」，實際買線量過才知道早就分開，錯的是橋墩的位置。先量再改。
- 改 `Map3DQuadTrackRender.swift` 的任何一行，都要同時更新 Android 測試 `QuadTrackRenderAndOverheadEnginesTest` 的雜湊。Swift 的測試不會提醒。
