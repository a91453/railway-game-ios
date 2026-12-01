# ROSTER-ARRANGE-SCROLL：運用表「編排」頁捲不動（0.6.0 (157)）

- 來源：作者 2026-12-02 螢幕錄影：橫拿 iPhone，「運用表」頁上下捲得動，切到「編排」後列與時刻上下左右都不動。
- 分支 `claude/project-thread-em54a9`。決策、存檔版本、golden、GameCore：不動。

## 原因

編排時車名列（`nameDrag`）、時刻格的 Canvas（`boxDrag`）與右欄待排的列車（`waitingDragGesture`）都用 `.gesture(長按 → 拖)`，`including: .all`。車名列與 Canvas 蓋滿兩個 ScrollView 的內容，iOS 18 之後這種 `.gesture` 會搶走 ScrollView 自己的捲動，所以整張表捲不動。「運用表」頁傳 `.subviews`，手勢沒作用，所以能捲。

#2627（ROSTERCRASH-2）修的是點「編排」卡死；它的 `TrainRosterArrangeUITests` 只查「捲動時 App 沒關」，沒查列有沒有動，所以沒抓到。

## 修正

- 第一次只把三個手勢改成 `.simultaneousGesture`：Simulator 上照樣紅（iOS 26 SDK 編出來，`.simultaneousGesture` 一樣搶捲動；Apple 論壇 thread 802903、806643、811434 有同樣回報，沒有官方解法）。
- 改用 UIKit 的長按（`TrainRosterHold`，`UIGestureRecognizerRepresentable` 包 `UILongPressGestureRecognizer`，0.35 秒）：手指在按滿之前移動就失敗，ScrollView 自己的捲動接手；按滿後開始拖，位置用 `context.converter.location(in:)` 換到原本的座標空間（車名：表格；格子：Canvas 自己；待排：整頁）。
- `@GestureState` 改 `@State`，放開或取消時清掉；原本記起點的 `nameTarget`／`heldBox`／`waitingTarget` 不用了（放開時用拖曳中記下的線，L3-7 的顧慮照舊）。
- 按住時 `.scrollDisabled(holding)`，表格（連裡面左右捲的時刻）與右欄停捲，放開恢復。
- 車名列加 `trainRoster.row.<train>` identifier；UI 測試記下第一列位置，拖過之後要上移 20 點以上；待排的車拖到列上之後要離開右欄（以前只查沒閃退）。

## 驗證

見 PR。左右捲動沒有 UI 測試（Canvas 不在無障礙樹上），同一個改法；實機手感 UNVERIFIED，等下一版 TestFlight。
