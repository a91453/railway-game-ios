# JAPAN-ONDEMAND（日本地圖要用時才下載，JAPAN-PACK-SPLIT 第 1 列）

## 進度

- 做了什麼：決策 1118。日本的六個 asset pack（含山口） 從 `prefetch` 改 `onDemand`；開航、在地圖清單點日本那一列、開日本的存檔、設定的「下載」才抓；手機上已有的照讀不重抓；啟動時不再為手機上沒有的日本地圖等 5 秒；下載中有百分比，失敗會自己再試。香港、羅瓦涅米不改。存檔版本、golden schema、GameCore 不動。
- 已驗證：Mac 本機 `swift build --build-tests -Xswiftc -warnings-as-errors` 與相關測試（PR 列出）；App 編譯交 `ios-build.yml`。
- 下一步的第一個指令：無（這張做完）。下面是留給後面的。

## 留下的

1. **實機驗證（下一次發版後，作者）**：決策 1118 §7 的三項。最要看的：新裝的手機「設定 → 地圖 → 日本地圖」是「尚未下載」而不是自己開始抓；按「下載」後有百分比、好了變「已下載」；原本就有日本地圖的手機更新後直接是「已下載」。有問題時「回報問題」的「地圖包：」那一行會寫 `mappack-fukuoka not asked for yet`／`downloading`／`used`。
2. **發版**：六份清單變了，`testflight.yml` 會上傳六個新版本的日本包，要和 build 一起送審（決策 858 第 9 點的規矩）。
3. **山口包（YAMAGUCHI-PACK，決策 1115）**：新清單 `fukuoka-yamaguchi.json` 已隨 #3052 進 main，本 PR 併 main 時改成 `"downloadPolicy": { "onDemand": {} }`；之後的新縣包也一樣，`MapPackDownloadsTests.testTheAssetPackManifestMatchesWhatTheAppAsksFor` 會擋 `prefetch`。
4. **JAPAN-PACK-SPLIT 第 2 列（未派，評分 2.30）**：各縣包用到才下載。要動的地方：`MapPackDownloads.inspect`（現在少一個縣的檔就 `incomplete`）、`OverseasMap.assetPackIDs`／`partFolders`（改成「這一局要的縣」）、`MapPack` 讀現有的縣、存檔開啟前等它要的縣、設定一縣一列。這張留下可以直接用的：`MapPackDownloads.ask`／`setAsker`、`noteAbsent`、`percent`、`MapPackChoices.wanted`（之後改成記到縣）、`MapPackDownloader.keepFetching` 與 `ensure`（已經照包算進度）。
5. 沒做：清單上的進度條（現在是一句話裡的百分比）；下載前不問行動網路（交給系統）。
