# comfort-companion（暫名）

日記 iOS app：星空裡飄著一朵雲，你寫的日記牠會讀、會記得，讀完在日記下面回你一段話。角色引擎沿用捏捏史萊姆（domyweb666/nienie-slime）。2026-12-25 從情感陪伴 app 改成日記；12-27 再收成只有寫日記，背景從窗台換成星空。
iPhone 版有雲朵、寫日記（可以用講的）、日記本、每天一則提醒（自己開）、記憶和 Face ID 鎖。聊天和一起呼吸的按鈕 12-27 拿掉了，程式還在。危機專線平常不出現，寫到危險的話才出現。
最新的程式在 `diary` 和 `cloud-ios` 分支。牠怎麼回話的規則寫在 `docs/SPEC.md` 的「牠怎麼說話」。

- `HANDOFF.md`：給 Claude Code 的交接，先讀這份。
- `docs/SPEC.md`：完整規格。
- `prototype/`：網頁原型。
- `ios/`：iPhone 版。
- `backend/edge/`：聊天後端。
- `docs/API.md`：App 和後端的介面。
- `docs/TEST-LIST.md`：多米親手測的清單。
