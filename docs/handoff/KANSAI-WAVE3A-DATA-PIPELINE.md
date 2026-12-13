# KANSAI-WAVE3A-DATA-PIPELINE

## 做了什麼

- `feat/1431-kansai-wave3a-data` 完成[決策 1431](../decisions/1431.md)四線 67 列與三系統 15 檔。地圖包、存檔和黃金情境不動。
- **VERIFIED（本機 macOS）**　重建雜湊一致，兩個 Python 環境各探索 291 項，分別跳過 6 和 22 項，零失敗。
- **UNVERIFIED**　離線缺 199 張圖磚，僅 1,030／3,658 個探測點匹配 RailCL。總控收尾提交。補圖後先依決策重建，複核東梅田地下段與兩處轉角，再評估接線。未跑 Swift。
