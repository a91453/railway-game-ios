# 京阪神 Wave 3 站表與語音對帳

[決策 1369](../../docs/decisions/1369.md) 的交付範圍是九條候選線和兩條既有對照線。遊戲仍讀原有地圖包。這份合約不會開賣路線、產生時刻表或改寫音檔。

## 在倉庫根目錄執行

只用 Python 3 標準庫，離線讀取工作樹。兩種輸出都先驗證合約與遊戲資料，有差異時列出問題並回傳 1。

```sh
python3 -I tools/kansai-map/kansai_wave3_contracts.py
python3 -I tools/kansai-map/kansai_wave3_contracts.py --ledger
python3 -I -m unittest discover -s tools/kansai-map -p test_kansai_wave3_contracts.py
```

隔離模式下，直接把相對檔名傳給 `-m unittest` 可能找不到頂層 `tools`。上面的探索指令指定了起始目錄，也可直接執行 `python3 -I tools/kansai-map/test_kansai_wave3_contracts.py`。

## 怎麼讀合約

[kansai_wave3_spec.json](kansai_wave3_spec.json) 的 `lines[].stations` 按站序排列。站碼只在一條線內唯一。阪急分支的 K、T 與東西線的 Z 尾碼供對帳使用，不能直接當作站牌文字。

| 鍵 | 用途 | 例子 |
|---|---|---|
| `線別\|code` | 指定一列，供 `shared` 與 `game.anchors` 引用 | `kitaosaka:NB\|M11` |
| `stationKey` | 繁中顯示名及站名語音鍵 | 中津 |
| `canonicalKey` | 同一站體共用的鍵 | 阪急兩線用 `hankyu\|中津`，地鐵用 `osakametro\|中津` |
| `線別\|stationKey` | `RealTrackLevel.declared` 的鍵，每線各自宣告 | `osakametro:T\|天王寺` |

- **站體**　197 列含 64 列既有、2 列波內重用、131 座新增，共 183 個站體鍵。既有對照線 HK 28 列、M 20 列，另有 16 列接回現有車站。`shared` 的 13 組列出共站成員。`separate` 每組內的鍵須兩兩分開。共站可以有不同的月台座標。
- **讀音**　`ja`、`stationKey`、`en` 是顯示名，`kana` 是平假名讀音，允許長音符。中、高風險的 `writtenText_ja` 取讀音，低風險取日文顯示名，C10 コスモスクエア保留平假名讀稿。44 列有 `osmKanaMatch` 標記，未標記的讀音仍需複核。
- **層級**　`trackLevels` 給 24 筆候選值，格式為 `[level, tier]`。同類別中，數字越大位置越高，地下則越淺。這是相對次序，沒有公尺單位。`undeclared` 保留 9 個不加宣告的線站組合。實際分站、疊層還要看 `RealLineStoreys.swift` 的站名、位置與交叉判斷。
- **現況**　`game` 記錄基準。驗證器比對 `kansai_lines.json` 的線別與站數、HK 和 M 全站序及三語名、其他路線 25 列同名或鄰接站。它另讀 `RealLineSharedCorridor.swift` 的整張層級表，遇到不認識的宣告格式會報錯。其他路線的速度、車型、班距不在檢查範圍。

## 錄音前先核對

用 `--ledger` 取得 Wave 3 待錄清單。180 個繁中鍵按下表分工，同一鍵只錄一組日英語音。

| 區塊 | 鍵數 | 處理方式 |
|---|---:|---|
| `game.audioKeys` | 54 | 兩語都在包內。新增站體中的中津、弁天町、森之宮可重用。 |
| `pronunciation.wave2` | 5 | 御影、春日野道、神戶三宮、九條、天滿橋。交接時核對兩語是否入包，避免漏錄或重錄。 |
| `pronunciation.pending` | 121 | 各錄日英兩語，共 242 段。用站名鍵回查 `writtenText_ja` 與 `en`。 |

驗證器讀取 `RailwayGameApp/Resources/MapPacks/kansai/` 的 `cab_stations_index.json` 與 `cab_stations.bin`，檢查檔數、語言、索引區間、逐段與整包 SHA-256，以及合約站名的別名和既有讀稿。現有日文錄音索引採顯示名，不能據此推斷聽感。78 個高風險鍵中 8 個已有錄音，另 70 個在待錄清單。先試聽十三、放出、喜連瓜破、四條畷和三田。文字改讀也要測沒有音檔時的播報。

## 分波接線

| 波次 | 路線與新增歸帳 | 實施重點 |
|---|---|---|
| 3A | NB 5、HKKB 14、HKTB 16、T 24，共 59 | 江坂 M11 與御堂筋共站。阪急在大阪梅田、十三接 HK，兩分支共用阪急中津。東梅田維持獨立。 |
| 3B | C 14、H 23、HZ 7、G 20，共 64 | 核對中央線跨 JR 的弁天町與森之宮。H、HZ 於京橋接環狀線，HZ、G 在尼崎接 JR A。驗證木津至松井山手的單線交會。 |
| 3C | Y 8 | 先測量 Y11–Y21 全部 11 站及配線。西梅田分站，本町、難波、大國町暫沿用御堂筋站體。 |

1. **先處理共用鍵。** 谷町四丁目算在 C18，T23 標為 `shared`。若依 3A、3B 順序實作，3A 先建這座站，3B 重用，兩波實際首次建立數為 60、63。阪急中津算在 HK-02，HK-02T 重用。阪急與 JR 的寶塚、塚口各自分站，寶塚兩邊均不加層級宣告。
2. **分清端點與中途站。** `RealLineAcquisition.swift` 的 `leavesAt` 有購買前置條件及首站檢查。NB 的江坂和 H 的京橋在此表為末站，接軌前核對行車方向。本町、天王寺在途中，要驗中途共站幾何。購買順序正反各跑一次，再拆除重買，量月台間距、淨空及站體數。
3. **逐波更新現況。** 先確認新增線、讀稿和宣告的差異，再同步調整 `game`、規劃與既有分類、數量斷言和突變測試。若另一波先改了地圖包或層級表，先核對重疊項目。保留京阪京橋、天滿橋、淀屋橋的分工邊界，不在本次代填京阪宣告。

## 待定與未驗證

江坂暫用 `osakametro|江坂`，北急營運系統和跨系統站體對照仍要定案。難波是否拆開四橋與御堂筋月台、宇宙廣場譯名、各站英文拼法及四橋線站序待複核。杭全為地名，未列為車站。天王寺暫用 T −1、M 0，本町與谷町四丁目暫設中央線較深，天滿橋地下順序和弁天町淨空都要實測。3B 需另驗混合單雙線、閉塞與時刻表。車型也須另核對，尤其中央線 400 系與 JR 207、321 系。

候選座標與部分讀音標記來自 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright)（ODbL）。本次沒有重新測量站點或逐站查證營運公司資料。
