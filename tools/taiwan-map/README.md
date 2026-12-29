# tools/taiwan-map

台鐵東部／南迴環島幹線（宜蘭線、北迴線、臺東線、南迴線）與四大支線（平溪線、內灣線、集集線、沙崙線）的資料合約、現況對帳表與驗證工具（決策 1357，`TAIWAN-EAST-SOUTH-DATA-PREP`）。

只用 Python 標準函式庫，不連網；所有檢查都直接讀本倉庫的資料檔與 Swift 原始碼。

## 檔案

- `taiwan_east_south_lines.json`：8 條路線、105 座不重複車站的資料合約，包含站序、台鐵站碼、里程、地圖座標、繁中／英文／日文三語站名、單雙線區間與可交會站、共站與路網接點、同音異系統站名、國／日語播報觀察清單、後續分波車庫與時刻表規劃，以及 `game` 遊戲現況快照。
- `taiwan_contracts.py`：合約自檢、對照遊戲資源檔檢查、對照 Swift 原始碼檢查與 Markdown 對帳表產生器。
- `test_taiwan_contracts.py`：53 項 `unittest`，同時驗證目前合約與遊戲完全一致，以及各檢查函式遇到缺漏或漂移時確實報錯。

## 指令

```sh
# 執行全部合約檢查（與遊戲現況逐項比對；有問題回傳 exit 1）
python3 -I tools/taiwan-map/taiwan_contracts.py

# 輸出 8 條路線與遊戲現況缺口的 Markdown 對帳表
python3 -I tools/taiwan-map/taiwan_contracts.py --ledger

# 跑全部單元測試
python3 -I -m unittest discover -s tools/taiwan-map -v
```

## CI 自動檢查

`.github/workflows/taiwan-map-tools.yml`（決策 1410）在 Ubuntu 上依序跑三支合約檢查（`taiwan_contracts.py`、`taiwan_branch_through_contracts.py --summary`、`taiwan_east_south_corridor_contracts.py`）與本資料夾全部單元測試（`python3 -B -m unittest discover -s tools/taiwan-map`）。pull request 和推上 `main` 時，只要改到下列檔案就會觸發，也可以手動執行：

- 本資料夾 `tools/taiwan-map/**`。
- `RailwayGameApp/Resources/RealRailways/` 裡工具會讀的檔：`tra.json`、`tra-schedule.json`、`tra-*-schedule.json`（各線時刻表，也涵蓋新加入的規劃時刻表）、`tra_branch_runs.json`、`tra_overtake_tracks.json`、`tra_platforms.json`、`tra_station_info.json`、`tra_track_sections.json`、`station_names.json`、`track_stations.geojson`。
- `Sources/GamePresentation/Resources/CabStations/taiwan/manifest.json`。
- Swift：`Sources/GamePresentation/` 的 `RealLineAcquisition.swift`、`RealLineTrackProfile.swift`、`RealLineDepot.swift`、`CabAnnouncerPronunciation.swift`、`RealStationData.swift`、`DemoRealLines.swift`，以及 `Sources/GameCore/Railway/TrainLength.swift`、`Sources/GameCore/Railway/TrainTypeCatalog.swift`、`Sources/GameCore/Geometry/WorldCoordinate.swift`。

決策 2417 起，同一支 workflow 也檢查真實軌道有沒有畫兩次（`tools/real-railways/duplicate_ways.py --check`）並跑 `tools/real-railways` 的測試；改到那個資料夾或 `rail_tracks.json`、`rail_dispatch.json`、`rail_structures.json` 時也會觸發。

工具若改成讀新的檔案，要在同一個 PR 把路徑加進這支 workflow 的 `pull_request` 與 `push` 兩份清單。

## 檢查項目

### 1. 合約自檢（不讀遊戲檔）

- `check_shape`：路線 id 唯一、`kind` 為 `trunk`/`branch`、三語線名非空、`wave == 0` 與 `sale != null` 雙向一致、每線至少 2 站。
- `check_stations`：同線無重複站名與站碼、4 位數站碼、三語站名非空且無頭尾空白、英文為 ASCII、里程嚴格遞增、座標落在台灣本島外框內、`passing_tracks` 為正整數或 `null`。
- `check_shared`：跨線共站（蘇澳新、花蓮、臺東、三貂嶺）的站碼、座標、三語站名、交會股數與旗標完全一致；`shared_stations` 與各線站序完全吻合；一站碼唯一對應一站名。
- `check_segments`：單雙線區間從首站連續覆蓋到末站無缺口、不回頭、同股道數不拆段；單線段依可停股數（`≥ 2`）精確切分 `passing` 與 `no_passing`；雙線段不列交會清單；`partly` 僅限雙線段且含兩處界點與 `(0, 1)` 平行比例。
- `check_sale`：已開賣區間必為路線自有區段、`platform_tracks` 與售賣站序完全一致、雙線旗標與售賣區間股道數吻合；`mixed: true`（單雙線混合，決策 1363）的區間必須單、雙線段都有，且有它的 `RealLineTrackProfile`。
- `check_pronunciation`：國語觀察清單僅含合約車站且注音格式合法；日語方針為 `undecided`/`onyomi`/`kunyomi`；日語候選讀音皆為平假名，且 `ja_candidates` 與 `ja_needs_reading` 不重複。
- `check_planned`：後續波次車庫必位於所服務每條線的車站上、股數為 `[最少, 最多]`、波次落在服務路線波次內；規劃時刻表僅對應未開賣路線、波次一致且檔名符合 `tra-<line>-schedule.json`。

### 2. 對照遊戲資源檔

比對 `RailwayGameApp/Resources/RealRailways/` 與 `Sources/GamePresentation/Resources/CabStations/taiwan/manifest.json`：

- `check_lines_in_game`：`tra.json` 站序與里程、`track_stations.geojson` 地圖座標（並確認與 `tra.json` 相距 `≤ 50 m`）、`tra_station_info.json` 站碼、`station_names.json`（`systems.tra_sched`）英日文站名、`tra_overtake_tracks.json` 可停股數，以及 `game.stations_without_names` 與 `names_pending` 同步。
- `check_tracks_in_game`：全部 101 個相鄰站對在 `tra_track_sections.json` 的股道數、長度誤差（`≤ 0.2 km`）與 `parallelFrac`（南迴線大武｜枋野 `0.739`）。
- `check_sale_in_game`：`tra_branch_runs.json` 的售賣站序與月台股數；尚未開賣路線的規劃時刻表檔案在資源目錄裡，若且唯若 `game.timetables_bundled` 列了它（決策 1402：`tra-south-link-schedule.json` 曾先收進遊戲、等南迴線開賣；決策 1601 開賣後清單是空的），且該清單只能列規劃中的時刻表。
- `check_neighbours_in_game`：合約路線與其他台鐵路線的銜接站（`junctions_outside`）、同一台鐵站名在 `tra.json` 跨線座標一致，以及與他系統同名車站（`homonyms`：新竹、新莊、景美、沙崙、頂埔）。
- `check_cab_audio`：台灣預錄站名語音清單涵蓋全部 105 站（現有 `en-US`、`zh-TW`），英文讀稿與 `shown(en)`（或 `audio_en`，如新城 (太魯閣) 的 `Xincheng, Taroko`）吻合，國語讀稿與站名一致。

### 3. 對照 Swift 原始碼

讀取 `Sources/GamePresentation/` 並與合約 `game` 區塊互鎖（若 Swift 宣告格式變更會直接丟 `ValueError` 而非靜默回空）：

- `check_sale_in_swift`：`RealLineAcquisition.swift` 的 `RealBranchLine.names`、`doubleTrack`、`japaneseNames`；`RealLineTrackProfile.swift` 的 `declared`；`RealLineDepot.swift` 的 `RealLineDepotSite`。
- `check_spoken_in_swift`：`CabAnnouncerPronunciation.swift` 的三語改讀表（包含關西表對所有三語鍵展開後，確認沒有其他地圖的同名站誤捕獲台灣車站）。
- `check_aliases_in_swift`：`RealStationData.swift` 的 `stationKey(_:)` 別名（目前為 `新城(太魯閣)` → `新城`）。

## 後續交接與更新流程

本合約刻意把「遊戲目前狀態」鎖在 `taiwan_east_south_lines.json` 的 `game` 節。每當後續 PR 推進到下一波時，請同步更新合約並跑完測試，讓資料與程式碼零漂移：

1. **Wave 1（混合單雙線鋪線接線）**（決策 1360 已完成）：將 `RealLineTrackProfile.of(_:)` 接入 `RealLineAcquisition` 鋪線流程，新增臺東線 8 段 `RealLineTrackProfile` 宣告後，將 `"tra:臺東線"` 加入 `game.track_profiles`。
2. **Wave 2（北迴線開賣＋花蓮機務段）**（決策 1360 已完成；花蓮機務段先只屬北迴線，臺東線開賣時再決定是否共用）：補齊 `station_names.json` 的 `新城 (太魯閣)`（並可視需求一併補 `新馬`）、新增 `tra-north-link-schedule.json`、註冊 `RealBranchLine.names` 與花蓮機務段後，更新 `北迴線` 的 `wave: 0`、`sale`、`names_pending`、`planned` 與 `game`。
3. **Wave 3（臺東線開賣＋玉里留置線＋臺東機務分段）**（決策 1363 已完成）：依 Wave 1 混合單雙線與 8 段切分上架臺東線（`sale.mixed: true`，`check_sale` 要求售賣區間同時有單線與雙線段，且 `game.track_profiles` 有 `tra:臺東線`），新增 `tra-taitung-schedule.json` 與臺東機務分段、玉里留置線（`game.depots` 的 `tra:臺東線`），兩者已從 `planned` 移除。花蓮不另設臺東線的機廠，也不共用北迴線的花蓮機務段（理由見決策 1363）；臺東機務分段是否也給南迴線用，留給 Wave 4 決定。
4. **Wave 4（南迴線開賣＋枋寮留置線）**（決策 1601 已完成）：南迴線以 `wave: 0`、`sale.mixed: true` 上架（`game.track_profiles` 有 `tra:南迴線`：枋野–大武一段雙線，即中央號誌–古莊號誌那段，其餘單線，沿用 `tra_track_sections.json` 的資料段）。`枋野` 的站名本來就在 `station_names.json`，班次一律通過不停（`passes`）。枋寮留置線（`game.depots` 的 `tra:南迴線`：`fangliao`）鋪在枋寮站外、屏東線方向；臺東的 4 組過夜車停在臺東自己的 4 股，不共用臺東線的臺東機務分段（理由見決策 1601）。`tra-south-link-schedule.json` 已從 `planned.timetables` 與 `game.timetables_bundled` 移除，`planned` 現在是空的。

## 尚未拍板的決策點（開賣前確認）

1. **南迴線枋野–大武股道處理**（決策 1601 已拍板）：沿用資料段，枋野–大武鋪雙線，代表真實的中央號誌–古莊號誌雙線段（維基百科：南迴線只有這段雙線）；中央、古莊兩個號誌站不加進站序。
2. **日語線名漢字寫法**：遊戲既有介面翻譯檔（`Japanese_T_Z.swift`）使用 `北廻線`、`台東線`、`南廻線`，而車庫列車故事（`GarageTrainStories.swift`）使用 `南迴線`；上架台鐵 `RealBranchLine.japaneseNames` 與介面鍵前需統一採用 `廻` 或 `迴`。
3. **日語播報讀音方針（`pronunciation.ja_policy`）**：台灣預錄語音目前僅有 `en-US` 與 `zh-TW`，日語仰賴 `AVSpeechSynthesizer`；日治時期地名（池上、瑞穗、豐田、鹿野、關山、山里）要採音讀（如 `ちじょう`、`ずいすい`）或日本讀法（如 `いけがみ`、`みずほ`）待拍板，並應以實機語音試聽 `zh_watch`（瀧溪、枋寮、枋山、枋野、內獅、菁桐、車埕）與 `ja_needs_reading` 16 站後再寫入 `CabAnnouncerPronunciation.swift`。
