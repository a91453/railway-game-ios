0.7.0 (173) 熱修與測試重點

這版新增：
- 列車展示新增阪急 1000 系（神戶線、寶塚線的八輛編成）。

修好了：
- 已裝過的地圖包有新版時，不再因重複排程錯誤（BAErrorDomain 100）卡在舊版，新版關西／各地場景包可正常完成下載更新。
- 大型路網開啟 3D 時，地圖包重試不再讓取消中的場景建置層層重疊耗盡記憶體導致閃退；首次載入畫面期間也不會誤把自動畫質鎖死在最低檔。
- 九州實景地圖已買豐肥本線時，熊本市電 A 系統不再因交會高度不足無法購買。
- 幫既有實景路線加蓋車庫時會補配時刻表所需列車，阪神本線也不再於無尼崎車庫狀態下誤售。

請幫忙看：
- 已裝過關西地圖包並跑過大型路網的存檔，更新到 173 後確認關西地圖包順利更新、開 3D 幾分鐘不閃退且自動畫質正常。
- 列車展示看阪急 1000 系；若遇問題請用 TestFlight 截圖回饋。

What's new in 0.7.0 (173)
- Train showcase: the Hankyu 1000 series of the Kobe and Takarazuka Lines.
Fixed:
- Installed map packs now update cleanly without stalling on a duplicate download error (BAErrorDomain 100).
- Opening 3D on a large network no longer piles up cancelled scene builds (crash) or locks automatic graphics quality to the lowest tier while loading.
- Kyushu map: Kumamoto Tram A Line can now be bought after the Hohi Line.
- Adding a depot to a real-world line now buys the trains its timetable needs, and the Hanshin Main Line requires its Amagasaki depot.
Please test updating from 172 on an existing Kansai save and opening 3D view. Report issues with TestFlight screenshot feedback.
