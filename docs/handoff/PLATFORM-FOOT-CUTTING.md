# PLATFORM-FOOT-CUTTING（高度與位置修正計畫第 3 階段：浮空月台、路塹切進月台）

派工：規劃 4（2026-11-29）。session：規劃 4 工作串「修浮空月台與路塹穿模」。分支 `claude/project-thread-3njq8t`。
決策：不取新號，寫在 `docs/decisions/375.md` 與 `392.md` 的「後來（2026-11-29）」。存檔版本、golden schema、GameCore 都不動。

## 進度

- 做到哪：程式、測試、決策後記、更新說明都在這張 PR；這個 session 壓縮兩次，照規矩開完 PR 就停，不接新工作。
- 已驗證（本機 Linux，Swift 6.4）：`swift build --build-tests -Xswiftc -warnings-as-errors` 乾淨；`Map3DPlatformFootTests` 11 個過；相關 25 個類別（路塹、查高層、月台、車站、高架、導軌、電車停留場等）過；`doc_numbers.py --check` 過。九條線 104 座月台：R1 68 → 0、R2 13 → 0。三角形：熊本 436,667 → 438,169（+0.34%），台北 2,378,763 → 2,379,365（+0.03%）。
- 下一步的第一個指令：看這張 PR 的 CI；紅了修，綠了就合（合之前確認 head 是綠的那個）。

## 做了什麼

見決策 375 的後記：地面月台的牆各自落到那一側地面下 0.3 m、高架與橋上月台的橋面加寬到月台外緣、月台兩端封口、月台旁的路塹在月台那一側讓到 5.4 m 再起坡（只管地面上的軌道）。

## 還留下什麼

1. **放置偏差門檻（#2889）已在這張 PR 接上**：`Map3DPlacementAuditTests.platformFaults` 的 R1 改量外側牆的牆腳（`LaidPlatform.drops`）對 `openGround`，R2 的地面在兩條路塹的接縫上（島式月台外緣）也算挖掉。小樣本 R1 香港 1 → 0，其餘不變（日本的 3 在熊本市電的區域，和修前一樣，沒有細查是哪三站）。**全量基準（`whole`）的 R1、R2 沒有重量**，這張合了之後每晚的 placement-audit 會報「比基準少」，照它列的值調低（門檻那一串本來就要在下一張重量全量）。
2. **全量沒有在本機量**：只量了台灣九條線（深澳、平溪、內灣、六家、沙崙、集集、安坑、淡海兩條）。全台、福岡、香港、羅瓦涅米的 R1、R2 留給每晚的 placement-audit 或 `PLACEMENT_AUDIT=1 PLACEMENT_AUDIT_ONLY=<taiwan|hongKong|japan|finland>`。
3. **不在這張單的範圍**（決策 375 後記「沒有做的」）：路面切入月台（D6，第 2b 階段）；「surface」區段的軌道離地 6–9 m（淡金鄧公、沙崙、中洲，月台現在有牆落地，軌道下面還是空的，屬 TRACK-GRADE-CAP 與高架引道）；電車停留場。

## UNVERIFIED

- macOS／Xcode 的建置、UI 測試、實機畫面：留給 CI 與 TestFlight。
- 截圖沒有拍（這是既有模型的幾何修正，不是新模型；實機上請看八斗子、海科館、十分、淡海輕軌的高架站）。
