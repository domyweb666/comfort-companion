# comfort-companion（暫名）

日記 iOS app：窗台上住著一隻雲朵，你寫的日記牠會讀、會記得，之後陪你聊。角色引擎沿用捏捏史萊姆（domyweb666/nienie-slime）。2026-12-25 從情感陪伴 app 改成這個定位。
iPhone 版有雲朵、寫日記、日記本、聊天、每天一則提醒（自己開）、一起呼吸、記憶和 Face ID 鎖。危機專線平常收在設定裡，寫到或講到危險的話才出現。聊天和日記目前都是固定回覆，後端寫好了還沒部署。
最新的程式在 `diary` 和 `cloud-ios` 分支，還沒在真的 iPhone 上跑過。牠怎麼回話照一份回話研究改過，規則寫在 `docs/SPEC.md` 的「牠怎麼說話」。

- `HANDOFF.md`：給 Claude Code 的交接，先讀這份。
- `docs/SPEC.md`：完整規格。
- `prototype/`：網頁原型。
- `ios/`：iPhone 版。
- `backend/edge/`：聊天後端。
- `docs/API.md`：App 和後端的介面。
- `docs/TEST-LIST.md`：多米親手測的清單。
