# ROSTER-ARRANGE-SCROLL：運用表「編排」頁捲不動（0.6.0 (157)）

- 來源：作者 2026-12-02 螢幕錄影：橫拿 iPhone，「運用表」頁上下捲得動，切到「編排」後列與時刻上下左右都不動。
- 分支 `claude/project-thread-em54a9`。決策、存檔版本、golden、GameCore：不動。

## 原因

編排時車名列（`nameDrag`）、時刻格的 Canvas（`boxDrag`）與右欄待排的列車（`waitingDragGesture`）都用 `.gesture(長按 → 拖)`，`including: .all`。車名列與 Canvas 蓋滿兩個 ScrollView 的內容，iOS 18 之後這種 `.gesture` 會搶走 ScrollView 自己的捲動，所以整張表捲不動。「運用表」頁傳 `.subviews`，手勢沒作用，所以能捲。

#2627（ROSTERCRASH-2）修的是點「編排」卡死；它的 `TrainRosterArrangeUITests` 只查「捲動時 App 沒關」，沒查列有沒有動，所以沒抓到。

## 修正

- 三個手勢改成 `.simultaneousGesture`：手指先移動就是捲動（長按在移動 10 點內就失敗），按住不動到時間才是拖。
- 按住的那一刻（`lineDrag`／`shiftDrag`／`waitingDrag` 有值）`.scrollDisabled(holding)`，表格與右欄停止捲動，放開再恢復；外層的 `.scrollDisabled` 也管住裡面左右捲的時刻。
- 車名列加 `trainRoster.row.<train>` 的 identifier，UI 測試記下第一列位置，拖過之後要往上移 20 點以上。

## 驗證

見 PR。左右捲動沒有 UI 測試（Canvas 不在無障礙樹上），同一個改法；實機手感 UNVERIFIED，等下一版 TestFlight。
