0.7.0 (177) 測試重點

這版新增：
- 台灣西部幹線新增彰化、員林、斗六與新營四座專屬 3D 站房；安坑、淡海、文湖、中捷綠線、高捷橘線與九州新幹線（博多綜合車輛所）改採真實股道機廠，長股道可前後停放多列列車。
- 日本實景路線接上近鐵 5820／9020／8A、山陽新幹線 N700／500 與 7 輛 JR 九州 883 系等實車，並精修由布院之森車頭、車燈與轉向架；3D 列車展示新增十款東京通勤與特快列車（均附車門開關動畫）。
- 3D 效能與 4–6 GB 裝置大幅減壓：新版本首次開啟 3D 改採分批建立模型包並導入裝置分級 GPU 緩衝區 LRU 回收，大幅壓低峰值記憶體；問題回報同步附上 MetricKit 每日記憶體指標。
- 無障礙與法務補齊：導入 Okabe-Ito 色盲友善路線配色、3D 建造列 44 pt 觸控熱區與動態字級／VoiceOver 修正，補齊 57 款日文車名與離線開源授權全文（含日本 PDL 1.0 條款）。
- 雙層隧道上下最小高差放寬至 6 公尺；芬蘭羅瓦涅米完成 1.0 地區潤飾，實景地圖亦新增港灣、加油站與公共建築地標。

修好了：
- 全面調校京阪神時刻表：大阪環狀線（全日 5 分鐘班距）、阪神本線（增配石屋川車庫）、JR 京都・神戶線、京阪、南海、山陽／東海道新幹線與關空特急遙皆準點發到，並支援單側機廠空車進站折返。
- 雙語車內廣播改依各語系播報正確路線與轉乘名；修正台灣真實地形先收購南迴線後再買屏東線於枋寮受阻的問題，以及 iPhone／iPad 藍圖與圖層表單文字重疊。

請幫忙看：
- 請實測 3D 首次載入與長時間切換的記憶體流暢度（尤其是 4–6 GB iPhone／iPad）；在京阪神試跑大阪環狀線、阪神本線與關空特急遙準點狀況；在台灣造訪彰化、員林、斗六、新營四座新站房與安坑／文湖／淡海／北屯／大寮真實機廠；並檢視 Okabe-Ito 配色、3D 建造列手感、雙語車內廣播與離線授權全文。若遇問題請用 TestFlight 截圖回饋。

What's new in 0.7.0 (177)
- Custom 3D stations arrive at Changhua, Yuanlin, Douliu, and Xinying on Taiwan's western trunk line, and new real-track depots with multi-train stabling tracks open for Ankeng, Danhai, Wenhu, Taichung Green, Kaohsiung Orange, and Kyushu Shinkansen (Hakata Depot).
- Japanese lines wire in real rolling stock (Kintetsu 5820/9020/8A, Sanyo Shinkansen N700/500, 7-car JR Kyushu 883) with a refined Yufuin no Mori cab and bogies; ten Tokyo commuter and express trains with animated doors join the 3D showcase.
- Major 3D memory reduction for 4–6 GB devices: first-launch 3D model packs now build in batches alongside a per-device GPU buffer LRU budget, and problem reports include MetricKit daily memory figures.
- Accessibility and credits: Okabe-Ito colorblind-safe line colours, 44 pt 3D build-bar touch targets, Dynamic Type and VoiceOver fixes, 57 Japanese train names, and offline open-source licences with Japanese PDL 1.0 notices.
- Stacked tunnels now clear at 6 m vertical separation, Rovaniemi receives 1.0 regional polish, and real-world maps add harbour, service-station, and civic landmarks.
Fixed:
- Full Kansai timetable tuning: Osaka Loop Line (5-minute headways all day), Hanshin Main Line (with Ishiyagawa Depot), JR Kyoto–Kobe, Keihan, Nankai, Sanyo/Tokaido Shinkansen, and Limited Express Haruka now run on time, with single-side depot turn-back support.
- Bilingual cabin announcements now speak official line and transfer names in each broadcast language; fixed laying the Pingtung Line after the South-Link Line at Fangliao and form text overlap on iPhone and iPad.
Please test 3D first-launch and sustained memory smoothness on 4–6 GB devices, Kansai timetable punctuality, the four new Taiwan stations and real-track depots, colorblind-safe colours, 3D build bar ergonomics, cabin announcements, and offline licences. Report issues with TestFlight screenshot feedback.
