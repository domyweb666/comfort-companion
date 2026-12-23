// care.js — 養成數值引擎（養成版 片 A1：肚子；A4 加上「餵」；B1 加上髒和睏）
//
// 對外只有幾個問法，全部是純函式：給它狀態和「現在幾點」，它回新的狀態，不改傳進來的東西。
// 這個檔不准碰畫面、聲音、存檔，也不准自己讀系統時間（Date.now 只出現在 makeClock 的預設值）。
// 網頁用 <script src="care.js"> 之後是全域的 CARE；node 用 require('./care.js')（測試在 care.test.js）。
// 規格：.vibe/PRD.md、.vibe/架構藍圖.md 的「養成數值引擎」、.vibe/標準清單.md「養成版 片 A1」。
(function (root, factory) {
  var m = factory();
  if (typeof module === 'object' && module.exports) module.exports = m;
  else root.CARE = m;
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  var HOUR = 3600e3;

  // 可調的數字。肚子：吃飽 1，fullHours 小時走到 0；低於 hungryAt 算餓。
  // 餵：一口加 bite；肚子低於 eatBelow 牠才肯吃（比 hungryAt 高，剛吃一口還吃得下第二口，飽了才推開）。
  //
  // 髒：身上固定 SPOTS 塊斑，各自 0 到 1，整體髒度是平均。時間過去照順序填（第 1 塊填滿換第 2 塊），乾淨後 dirtHours 小時全滿；
  // 揉掉哪一塊就扣哪一塊，之後再髒也是先補那一塊。超過 dirtyAt 算明顯髒。
  // 睏：tired 0 到 1，醒著 tiredHours 小時走到 1，超過 sleepyAt 算睏（20×0.7＝睡醒後 14 小時）。
  // nap 是睡著那一刻的時間（0 表示醒著）。睡著時 sleepHours 小時可以把 1 降到 0；睡滿就歸零、自己醒，剩下的時間照醒著算。
  //
  // 健康（C1）：肚子到 0 或髒到滿（六塊全滿）之後再放 sickHours 小時就生病；兩個沙漏各記各的「見底時間」，離開見底就歸零。
  // 好起來：不餓、不髒、不睏（睡著、或這次生病裡哄睡過也算）連續 healMinutes 分鐘。中途又不及格就重新算。
  // 熟度：生病期間每過一天扣生病前的 trDrop，最多扣到剩 trFloor；熟度本身不在這裡，由呼叫的人把現在的值傳進 toll()。
  var K = { fullHours: 12, hungryAt: 0.5, eatBelow: 0.75, bite: 0.6, dirtHours: 48, dirtyAt: 0.5, tiredHours: 20, sleepyAt: 0.7, sleepHours: 6,
    sickHours: 36, healMinutes: 3, trDrop: 0.05, trFloor: 0.5 };
  var SPOTS = 6;

  function num(x, fallback) { return typeof x === 'number' && isFinite(x) ? x : fallback; }
  function clamp01(x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
  function knobs(k) {
    var fh = num(k && k.fullHours, K.fullHours), ha = num(k && k.hungryAt, K.hungryAt);
    var eb = num(k && k.eatBelow, K.eatBelow), bt = num(k && k.bite, K.bite);
    var pos = function (name) { var x = num(k && k[name], K[name]); return x > 0 ? x : K[name]; };
    return { fullHours: fh > 0 ? fh : K.fullHours, hungryAt: clamp01(ha), eatBelow: clamp01(eb), bite: bt > 0 ? clamp01(bt) : K.bite,
      dirtHours: pos('dirtHours'), dirtyAt: clamp01(num(k && k.dirtyAt, K.dirtyAt)), tiredHours: pos('tiredHours'), sleepyAt: clamp01(num(k && k.sleepyAt, K.sleepyAt)), sleepHours: pos('sleepHours'),
      sickHours: pos('sickHours'), healMinutes: pos('healMinutes'), trDrop: clamp01(num(k && k.trDrop, K.trDrop)), trFloor: clamp01(num(k && k.trFloor, K.trFloor)) };
  }

  // 斑的陣列：永遠回一份新的、長度剛好 SPOTS、每個在 0 到 1。
  function spots(a) {
    var out = [];
    for (var i = 0; i < SPOTS; i++) out.push(clamp01(num(Array.isArray(a) ? a[i] : 0, 0)));
    return out;
  }
  // 寵物代號 → 第一次動牠的熟度之前的舊值。只收 0 到 1 的數字，最多 20 筆。
  function backups(o) {
    var out = {}, n = 0;
    if (o && typeof o === 'object' && !Array.isArray(o)) Object.keys(o).forEach(function (key) {
      if (n < 20 && /^[a-z0-9_-]{1,24}$/i.test(key) && typeof o[key] === 'number' && isFinite(o[key])) { out[key] = clamp01(o[key]); n++; }
    });
    return out;
  }
  // 健康那幾格。starveAt／filthAt 肚子、髒度見底的時刻；sickAt 生病的時刻；wellAt 開始及格的時刻（都是 0 表示沒有）；
  // soothed 這次生病哄睡過；sickPet／sickTr 生病前是哪一隻、熟度多少（-1 還沒記）；shed 這次已經扣掉多少熟度；trBak 舊值備份。
  function healthy() { return { starveAt: 0, filthAt: 0, sickAt: 0, wellAt: 0, soothed: 0, sickPet: '', sickTr: -1, shed: 0, trBak: {}, wishDay: 0, wish: '', wishDone: 0 }; }
  // 組一個狀態
  function make(full, t, dirt, tired, nap, health) {
    var h = health || healthy();
    return { v: 1, full: full, t: t, dirt: dirt, tired: tired, nap: nap, starveAt: h.starveAt, filthAt: h.filthAt, sickAt: h.sickAt, wellAt: h.wellAt,
      soothed: h.soothed, sickPet: h.sickPet, sickTr: h.sickTr, shed: h.shed, trBak: h.trBak, wishDay: h.wishDay || 0, wish: h.wish || '', wishDone: h.wishDone || 0 };
  }

  // 每日願望（E1）。wishDay 是哪一天抽的（本地日期 20270105 這種整數，0 是沒有）；wish 牠想要什麼；wishDone 做到了沒。
  // 這三格跟健康那幾格放同一包帶著走（make 的 h）。壞值一律當作沒有願望。
  var WISHES = ['eat', 'wash', 'sleep', 'purr'];
  function dayOf(now) {
    var d = new Date(num(now, NaN)), y = d.getFullYear();
    return y >= 1970 && y <= 9999 ? y * 10000 + (d.getMonth() + 1) * 100 + d.getDate() : 0;
  }
  function wishOf(s) {
    var day = num(s.wishDay, 0), ok = WISHES.indexOf(s.wish) >= 0 && day === Math.floor(day) && day >= 19700101 && day <= 99991231;
    return ok ? { wishDay: day, wish: s.wish, wishDone: s.wishDone ? 1 : 0 } : { wishDay: 0, wish: '', wishDone: 0 };
  }

  // 剛裝好：吃飽、乾淨、不睏、醒著、健康。
  function fresh(now) { return make(1, num(now, 0), spots(), 0, 0); }

  // 把任何讀進來的東西變成合法的狀態：缺的、不是數字的用預設值，數字夾在範圍內。
  function sane(raw, now) {
    var n = num(now, 0), s = raw && typeof raw === 'object' ? raw : {};
    var t = num(s.t, n), nap = num(s.nap, 0);
    var when = function (x) { x = num(x, 0); return x > 0 ? Math.min(x, t) : 0; };
    var sickTr = num(s.sickTr, -1);
    var w = wishOf(s);
    return make(clamp01(num(s.full, 1)), t, spots(s.dirt), clamp01(num(s.tired, 0)), nap > 0 ? Math.min(nap, t) : 0,
      { wishDay: w.wishDay, wish: w.wish, wishDone: w.wishDone, starveAt: when(s.starveAt), filthAt: when(s.filthAt), sickAt: when(s.sickAt), wellAt: when(s.wellAt), soothed: s.soothed ? 1 : 0,
        sickPet: typeof s.sickPet === 'string' ? s.sickPet.slice(0, 24) : '', sickTr: sickTr >= 0 ? clamp01(sickTr) : -1, shed: clamp01(num(s.shed, 0)), trBak: backups(s.trBak) });
  }

  function dirtSum(s) { var x = 0; for (var i = 0; i < SPOTS; i++) x += s.dirt[i]; return x; }
  // 現在顧得及不及格：不餓、不髒、不睏（睡著或哄睡過也算）。
  function fine(s, kk) {
    return s.full >= kk.hungryAt - 1e-9 && dirtSum(s) / SPOTS < kk.dirtyAt - 1e-9 && (s.nap > 0 || !!s.soothed || s.tired < kk.sleepyAt - 1e-9);
  }
  // 數字剛變過之後，把健康那幾格對齊（直接改傳進來的 s，呼叫的人給的都是新的一份）。
  function settle(s, kk) {
    var now = Math.max(1, s.t);
    if (s.full > 1e-9) s.starveAt = 0; else if (!s.starveAt) s.starveAt = now;
    if (dirtSum(s) < SPOTS - 1e-9) s.filthAt = 0; else if (!s.filthAt) s.filthAt = now;
    if (!s.sickAt) {
      var bottom = Math.min(s.starveAt || Infinity, s.filthAt || Infinity);
      s.wellAt = 0; s.soothed = 0; s.sickPet = ''; s.sickTr = -1; s.shed = 0;
      if (s.t - bottom >= kk.sickHours * HOUR - 0.5) s.sickAt = Math.max(1, bottom + kk.sickHours * HOUR);
    }
    if (s.sickAt) { if (!fine(s, kk)) s.wellAt = 0; else if (!s.wellAt) s.wellAt = now; }
    return s;
  }
  // 什麼都不做的話，幾點會開始不及格（給「關掉的這段時間有沒有好起來」用）。
  function failAt(s, kk) {
    var at = s.t + (s.full - kk.hungryAt) * kk.fullHours * HOUR;
    at = Math.min(at, s.t + (kk.dirtyAt * SPOTS - dirtSum(s)) / SPOTS * kk.dirtHours * HOUR);
    if (!s.soothed) {
      var awake = kk.sleepyAt * kk.tiredHours * HOUR;
      at = Math.min(at, s.nap ? s.nap + kk.sleepHours * HOUR + awake : s.t + awake - s.tired * kk.tiredHours * HOUR);
    }
    return at;
  }

  // 只換「這些數字是幾點算的」，不算中間過的時間。睡著的話，睡著的時刻一起平移（已經睡多久不變）。
  function rebase(state, now) {
    var n = num(now, NaN), s = sane(state, n);
    if (!isFinite(n)) return s;
    var move = function (x) { return x ? Math.max(1, x + (n - s.t)) : 0; };
    return make(s.full, n, s.dirt, s.tired, move(s.nap), { starveAt: move(s.starveAt), filthAt: move(s.filthAt), sickAt: move(s.sickAt), wellAt: move(s.wellAt),
      soothed: s.soothed, sickPet: s.sickPet, sickTr: s.sickTr, shed: s.shed, trBak: s.trBak, wishDay: s.wishDay, wish: s.wish, wishDone: s.wishDone });
  }

  // 時間走到 now：肚子照比例往下掉，到 0 就停；髒照順序往斑裡填；醒著越來越睏，睡著越睡越不睏。
  // 時間倒退（now 比上次記的還早，例如手機時間被往回調）當作沒過時間，並把記的時間改成 now，
  // 之後從 now 繼續走。不這樣做的話牠會凍住，直到真實時間追上原本記的那一刻。
  function advance(state, now, k) {
    var kk = knobs(k), n = num(now, NaN), s = sane(state, n);
    if (!isFinite(n)) return s;
    var dt = n - s.t;
    if (!(dt > 0)) return settle(rebase(s, n), kk);
    settle(s, kk);
    // 這段時間裡有沒有好起來：及格撐滿 healMinutes 分鐘，而且撐滿之前沒有因為放太久又不及格
    if (s.sickAt && s.wellAt) { var cureAt = s.wellAt + kk.healMinutes * 60e3; if (cureAt <= n && cureAt <= failAt(s, kk)) s.sickAt = 0; }
    // 這段時間裡見底的話，記下是幾點見底的（不是現在）
    if (s.full > 1e-9 && s.full - dt / (kk.fullHours * HOUR) <= 1e-9) s.starveAt = Math.round(s.t + s.full * kk.fullHours * HOUR);
    var had = dirtSum(s);
    if (had < SPOTS - 1e-9 && had + dt / (kk.dirtHours * HOUR) * SPOTS >= SPOTS - 1e-9) s.filthAt = Math.round(s.t + (SPOTS - had) / SPOTS * kk.dirtHours * HOUR);
    var pour = dt / (kk.dirtHours * HOUR) * SPOTS, dirt = s.dirt;
    for (var i = 0; i < SPOTS && pour > 0; i++) { var add = Math.min(pour, 1 - dirt[i]); dirt[i] += add; pour -= add; }
    var tired = s.tired, nap = s.nap, awake = dt;
    if (nap) {
      var end = nap + kk.sleepHours * HOUR;
      tired = Math.max(0, tired - Math.max(0, Math.min(n, end) - s.t) / (kk.sleepHours * HOUR));
      if (n >= end) { tired = 0; nap = 0; awake = n - Math.max(s.t, end); } else awake = 0;
    }
    var full = clamp01(s.full - dt / (kk.fullHours * HOUR));
    return settle(make(full <= 1e-9 ? 0 : full, n, dirt, clamp01(tired + awake / (kk.tiredHours * HOUR)), nap, s), kk);
  }

  // 給畫面和面板看的讀數。
  function read(state, k) {
    var kk = knobs(k), s = sane(state, 0);
    var starving = s.full <= 0, hungry = s.full < kk.hungryAt;
    var dirtK = 0;
    for (var i = 0; i < SPOTS; i++) dirtK += s.dirt[i] / SPOTS;
    var sleepy = s.tired >= kk.sleepyAt - 1e-9;                  // 1e-9：剛好 14 小時不要被小數誤差算成還不睏
    var sick = s.sickAt > 0, healK = sick && s.wellAt ? clamp01((s.t - s.wellAt) / (kk.healMinutes * 60e3)) : 0;
    return {
      sick: sick,
      healing: sick && s.wellAt > 0,
      healK: healK,
      healthPct: sick ? Math.min(99, Math.floor(healK * 100)) : 100,
      sickK: sick ? Math.max(0.01, 1 - healK) : 0,                // 生病的樣子要多明顯：好轉中慢慢變淡
      dirt: dirtK,
      dirtPct: Math.round(dirtK * 100),
      dirty: dirtK >= kk.dirtyAt - 1e-9,
      spots: s.dirt,
      tired: s.tired,
      tiredPct: Math.round(s.tired * 100),
      sleepy: sleepy,
      asleep: s.nap > 0,
      sleepK: sleepy && !s.nap ? 0.5 + 0.5 * Math.min(1, Math.max(0, (s.tired - kk.sleepyAt) / Math.max(1e-6, 1 - kk.sleepyAt))) : 0,   // 睏的樣子要多明顯
      full: s.full,
      fullPct: Math.round(s.full * 100),
      hungry: hungry,
      starving: starving,
      label: starving ? '很餓' : hungry ? '餓' : '',
      wants: s.full < kk.eatBelow,                               // 現在給牠食物，牠吃不吃
      hungerK: hungry && kk.hungryAt > 0 ? 0.5 + 0.5 * (1 - s.full / kk.hungryAt) : 0   // 餓的樣子要多明顯：剛開始餓 0.5，餓到底 1，不餓 0
    };
  }

  // 餵一口。先把時間走到 now 再加；不肯吃（已經夠飽）就原樣回來。回 { st 新狀態, ate 有沒有吃 }。
  function feed(state, now, k) {
    var kk = knobs(k), s = advance(state, now, k);
    if (!(s.full < kk.eatBelow)) return { st: s, ate: false };
    return { st: settle(make(clamp01(s.full + kk.bite), s.t, s.dirt, s.tired, s.nap, s), kk), ate: true };
  }

  // 洗掉第 i 塊斑的 amt（剩不到 0.02 直接清掉）；i 是 -1 就整隻洗乾淨。回 { st 新狀態, washed 洗掉多少（整體髒度的比例） }。
  function wash(state, now, i, amt, k) {
    var kk = knobs(k), s = advance(state, now, kk), a = clamp01(num(amt, 1)), before = 0, after = 0;
    for (var j = 0; j < SPOTS; j++) {
      before += s.dirt[j];
      if (i === -1) s.dirt[j] = 0;
      else if (i === j) { s.dirt[j] = Math.max(0, s.dirt[j] - a); if (s.dirt[j] < 0.02) s.dirt[j] = 0; }
      after += s.dirt[j];
    }
    return { st: settle(s, kk), washed: (before - after) / SPOTS };
  }

  // 哄睡：睏了才睡得著。回 { st, slept 這次有沒有睡著 }。
  function sleep(state, now, k) {
    var kk = knobs(k), s = advance(state, now, kk);
    if (s.nap || !read(s, kk).sleepy) return { st: s, slept: false };
    if (s.sickAt) s.soothed = 1;
    return { st: settle(make(s.full, s.t, s.dirt, s.tired, Math.max(1, s.t), s), kk), slept: true };
  }

  // 叫醒。回 { st, woke 本來有沒有在睡, ms 睡了多久, gain 回復多少（睏的數字降掉的比例，最多 1） }。
  function wake(state, now, k) {
    var kk = knobs(k), s = advance(state, now, kk);
    if (!s.nap) return { st: s, woke: false, ms: 0, gain: 0 };
    var ms = Math.max(0, s.t - s.nap);
    return { st: settle(make(s.full, s.t, s.dirt, s.tired, 0, s), kk), woke: true, ms: ms, gain: Math.min(1, ms / (kk.sleepHours * HOUR)) };
  }

  // 現在是不是生病（E1 的每日願望問這個）。
  function isSick(state) { return sane(state, 0).sickAt > 0; }

  // 這個願望現在做不做得到（抽的時候、畫泡泡的時候都問它）。抽「想洗」要有一塊看得清楚的斑（0.3），之後只要還有斑就算。
  function doable(s, kk, kind, drawing) {
    if (kind === 'eat') return s.full < kk.eatBelow;
    if (kind === 'wash') return s.dirt.some(function (v) { return v >= (drawing ? 0.3 : 0.05); });
    if (kind === 'sleep') return !s.nap && s.tired >= kk.sleepyAt - 1e-9;
    return kind === 'purr' && (drawing || !s.nap);
  }
  // 日期加種子的亂數（同樣的輸入永遠同一個數），0 以上、1 以下。
  function hash01(a, b) {
    var x = (Math.imul(a >>> 0, 2654435761) ^ Math.imul((b >>> 0) + 1, 1597334677)) >>> 0;
    x = Math.imul(x ^ (x >>> 16), 2246822507) >>> 0; x = Math.imul(x ^ (x >>> 13), 3266489909) >>> 0;
    return ((x ^ (x >>> 16)) >>> 0) / 4294967296;
  }
  // 換天就抽今天的願望。seed 是寵物的種子；salt 大於 0 是面板的「重抽」（當天也換，盡量換成別種）。回 { st 新狀態, changed 有沒有改到願望 }。
  // 同一天不重抽。日期倒退（手機時間往回調、快轉過再重開）只把日期改記成今天，願望和做了沒照舊。
  // 生病不抽；舊的那天的願望直接清掉。
  function wishRoll(state, now, seed, salt, k) {
    var kk = knobs(k), s = advance(state, now, kk), day = dayOf(now);
    if (!day) return { st: s, changed: false };
    var again = num(salt, 0) > 0;
    if (s.wish && !again) {
      if (s.wishDay === day) return { st: s, changed: false };
      if (s.wishDay > day) { s.wishDay = day; return { st: s, changed: true }; }
    }
    if (s.sickAt) {
      if (!s.wish || s.wishDay === day) return { st: s, changed: false };
      s.wishDay = 0; s.wish = ''; s.wishDone = 0; return { st: s, changed: true };
    }
    var pool = WISHES.filter(function (w) { return doable(s, kk, w, true); });
    if (again && pool.length > 1) pool = pool.filter(function (w) { return w !== s.wish; });
    s.wish = pool[Math.floor(hash01(day, num(seed, 0) + num(salt, 0) * 7919) * pool.length)];
    s.wishDay = day; s.wishDone = 0;
    return { st: s, changed: true };
  }
  // 現在泡泡該畫什麼：'' 就是不畫（沒願望、不是今天的、做過了、生病、現在做不到）。
  function wishShow(state, now, k) {
    var kk = knobs(k), s = advance(state, now, kk);
    return s.wish && !s.wishDone && !s.sickAt && s.wishDay === dayOf(now) && doable(s, kk, s.wish, false) ? s.wish : '';
  }

  // 剛做了一件事（kind）：是不是今天的願望。是的話記成做到了（當天只算一次）。回 { st, met }。生病時不算。
  function wishHit(state, now, kind, k) {
    var s = advance(state, now, knobs(k));
    var met = !!s.wish && s.wish === kind && !s.wishDone && !s.sickAt && s.wishDay === dayOf(now);
    if (met) s.wishDone = 1;
    return { st: s, met: met };
  }

  // 生病扣熟度。pet 是哪一隻，tr 是牠現在的熟度（0 到 1）。回 { st 新狀態, tr 熟度該是多少 }。
  // 呼叫的人要先把 st 存起來（裡面有舊值備份），存成功了才可以把新的 tr 寫回熟度存檔。
  // 健康、不是生病時記下的那一隻：熟度原樣。扣的量以 0.001 為一格，生病前的熟度是底，最多扣到剩 trFloor。
  function toll(state, now, pet, tr, k) {
    var kk = knobs(k), s = advance(state, now, kk), cur = num(tr, NaN);
    if (!s.sickAt || !isFinite(cur) || typeof pet !== 'string' || !/^[a-z0-9_-]{1,24}$/i.test(pet)) return { st: s, tr: tr };
    cur = clamp01(cur);
    if (s.sickTr < 0) {
      s.sickPet = pet; s.sickTr = cur; s.shed = 0;
      if (!(pet in s.trBak)) s.trBak[pet] = cur;
    }
    if (s.sickPet !== pet) return { st: s, tr: tr };
    var days = Math.max(0, s.t - s.sickAt) / (24 * HOUR), floor = s.sickTr * kk.trFloor;
    var due = Math.floor(Math.min(s.sickTr - floor, s.sickTr * kk.trDrop * days) * 1000 + 1e-6) / 1000, d = due - s.shed;
    if (!(d > 1e-9)) return { st: s, tr: tr };
    s.shed = due;
    return { st: s, tr: Math.max(cur - d, Math.min(cur, floor)) };
  }

  // 「現在幾點」的入口。養成的程式一律問它，不直接讀系統時間。
  // skip(ms) 把時鐘往後撥（面板快轉、自測用）；只能往後，負的、不是數字的不理。
  function makeClock(sysNow) {
    var sys = typeof sysNow === 'function' ? sysNow : function () { return Date.now(); };
    var off = 0;
    return {
      now: function () { return sys() + off; },
      skip: function (ms) { if (typeof ms === 'number' && isFinite(ms) && ms > 0) off += ms; return off; },
      skipped: function () { return off; }
    };
  }

  return { K: K, SPOTS: SPOTS, HOUR: HOUR, WISHES: WISHES, dayOf: dayOf, wishRoll: wishRoll, wishShow: wishShow, wishHit: wishHit, fresh: fresh, sane: sane, rebase: rebase, advance: advance, read: read, feed: feed, wash: wash, sleep: sleep, wake: wake, isSick: isSick, toll: toll, makeClock: makeClock };
});
