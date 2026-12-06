---
name: ui-review
description: 畫面怎麼做、怎麼審：觸控範圍與字級（Dynamic Type）、資料畫面的數字、截圖驗收、回饋稽核、Liquid Glass、SwiftUI 效能。做或改任何 SwiftUI 畫面、面板、清單、圖表之前先讀，也用於審查畫面。Use before building or changing any SwiftUI screen, panel, list or chart in the app (RailwayGameApp/Views), and when reviewing a screen or a pull request's interface changes.
---

# 畫面的做法與審查：公開的程式規則

完整的介面審查清單、截圖驗收流程、回饋稽核表、Liquid Glass 與 SwiftUI 陷阱及取捨紀錄，2026-12-06 搬至私有庫 `a91453/railway-assets-private-2`（`../railway-assets-private-2/docs/studio/skills/ui-review.md`）。**做或改任何畫面之前先讀那一份**；畫風與動態另見 [art-style](../art-style/SKILL.md)、[motion](../motion/SKILL.md) 與 `docs/UI_THEME.md`。

## 公開程式規則與檢查

- 觸控目標 ≥ 44×44 pt，互動元件用 `Button`（不以 `onTapGesture` 取代）；字級走系統文字樣式與 Dynamic Type；顏色只從 `Theme`／`Palette` 取。
- `body` 保持輕量：`ForEach` 用穩定 ID，昂貴計算放背景或 memo，非同步工作用 `.task`，最低版本為 iOS 26。
- 畫面邏輯優先放在 `GamePresentation`，以 Linux 測試驗證：
  `swift test --skip-build --filter "<Class>"`（對比 `ThemeContrastTests`、動態 `InterfaceMotionTests`）。
- 外部參考之 MIT 授權全文保留於本目錄 `licenses/`。
- 照 `CLAUDE.md` 回報 VERIFIED／UNVERIFIED（Simulator UI 測試與實機觸覺／聲音另驗）。
