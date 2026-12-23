# 雲朵外觀網頁原型

- 來源：nienie-slime 的 `fun-v2.68`（`5ff4c12`）`prototype/web`，複製過來改；捏捏史萊姆那邊沒有動。
- 長相都在 `web/cloud.js`：鼓包 `PUFFS`、下緣 `FLOOR`、腮紅與心情色濃度 `LOOK`。
- 在 `web/index.html` 改的接點：雲朵角色（`id:'cloud'`）、著色器 `cld` 那一段、嘴 `drawMouth`、鼓包代替偽足 `cloudPods`。
- 材質用麻糬，手感數字沒有改。養成（餓、髒、生病）預設關。
- `fuzz.js` 會強制用黏土參數，測雲朵時要用 `FZ.over` 帶入 `PRESETS.mochi`。
- 開啟：`python -m http.server 8810 --directory prototype/web`，再開 http://127.0.0.1:8810/
