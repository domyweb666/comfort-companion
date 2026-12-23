// care-save.js — 養成存檔（養成版 片 A2）
//
// 對外只有「讀」和「寫」。存在哪裡由呼叫的人傳進來（網頁傳 localStorage，測試傳假的），這個檔自己不碰 localStorage、
// 不讀系統時間、不碰畫面。數字合不合理交給 care.js 的 sane()。
// 用自己的一格 nienie.care，絕不讀寫 nienie.imp、nienie.brain、nienie.walk、nienie.view 等現有的 key。
// 壞掉的原文留一份在 nienie.care.bad（只留最近一份），不直接清掉。
// 規格：.vibe/安全標準.md「本機存檔」、.vibe/標準清單.md「養成版 片 A2」。測試在 care-save.test.js。
//
// 存的樣子（版本 1）：{"v":1,"full":0.333333,"t":1800000000000,"on":1,"dirt":[1,0.5,0,0,0,0],"tired":0.4,"nap":0}
//   full 肚子 0 到 1；t 這些數字是幾點算的（毫秒）；on 養成總開關。
//   C1 加的：starveAt、filthAt 肚子、髒度幾點見底；sickAt 幾點生病的；wellAt 幾點開始顧到及格的（都是 0 表示沒有）；
//     soothed 這次生病哄睡過沒有；sickPet、sickTr 生病前是哪一隻、熟度多少（-1 還沒記）；shed 這次扣掉多少熟度；
//     trBak 第一次動某一隻的熟度之前的舊值。舊存檔沒有這幾個欄位：當作健康。
//   E1 加的：wishDay 願望是哪一天抽的（20270105，0 是沒有）；wish 牠想要什麼（'eat'｜'wash'｜'sleep'｜'purr'｜''）；wishDone 做到了沒。舊存檔沒有：當作沒有願望。
//   B1 加的：dirt 身上每一塊斑 0 到 1；tired 睏 0 到 1；nap 幾點睡著的（0 是醒著）。舊存檔沒有這三個欄位：當作乾淨、不睏、醒著，版本號不變。
// 之後改格式：VERSION 加 1，在 UP 補一條「從舊版轉成下一版」，舊資料才讀得回來。
(function (root, factory) {
  var care = typeof module === 'object' && module.exports ? require('./care.js') : root.CARE;
  var m = factory(care);
  if (typeof module === 'object' && module.exports) module.exports = m;
  else root.CARESAVE = m;
})(typeof self !== 'undefined' ? self : this, function (CARE) {
  'use strict';

  var KEY = 'cloud.care', BAD_KEY = 'cloud.care.bad', VERSION = 1, MAX_LEN = 4096;

  // 舊版轉新版：UP[n] 把版本 n 的資料轉成 n+1。現在只有版本 1，所以是空的。
  var UP = {};

  function get(store, key) { try { return store ? store.getItem(key) : null; } catch (_) { return undefined; } }
  function put(store, key, val) { try { if (!store) return false; store.setItem(key, val); return true; } catch (_) { return false; } }

  function result(st, on, status, writable) { return { st: st, on: on, status: status, writable: writable }; }

  // 讀。永遠回一個能用的狀態，不丟例外。
  // status：none 沒存過｜ok 讀到了｜bad 壞資料（已備份，能救的欄位留著）｜newer 比這版新（這次不寫，免得蓋掉）｜nostore 存不了
  // ver 只給測試用（假裝現在是更新的版本，驗舊資料轉得上來），平常不傳。
  function load(store, now, ver) {
    var VER = typeof ver === 'number' ? ver : VERSION;
    var raw = get(store, KEY);
    if (raw === undefined) return result(CARE.fresh(now), 1, 'nostore', true);
    if (raw === null) return result(CARE.fresh(now), 1, 'none', true);

    var o = null;
    if (typeof raw === 'string' && raw.length <= MAX_LEN) { try { o = JSON.parse(raw); } catch (_) { o = null; } }
    if (!o || typeof o !== 'object' || Array.isArray(o)) {
      put(store, BAD_KEY, String(raw).slice(0, MAX_LEN));
      return result(CARE.fresh(now), 1, 'bad', true);
    }

    var v = o.v, status = 'ok', writable = true;
    if (typeof v !== 'number' || !isFinite(v) || v < 1 || v !== Math.floor(v)) {
      put(store, BAD_KEY, raw); status = 'bad';                 // 版本號壞了：欄位能救就救
    } else if (v > VER) {
      status = 'newer'; writable = false;                       // 新版存的：讀得懂的欄位拿來用，但不寫回去
    } else {
      while (v < VER) {
        if (typeof UP[v] !== 'function') { put(store, BAD_KEY, raw); status = 'bad'; break; }
        try { o = UP[v](o) || {}; } catch (_) { put(store, BAD_KEY, raw); status = 'bad'; o = {}; break; }
        v++;
      }
    }
    return result(CARE.sane(o, now), o.on === 0 ? 0 : 1, status, writable);
  }

  // 寫。成功回 true。只寫 nienie.care 這一格。
  function save(store, state, on) {
    var s = CARE.sane(state, 0);
    return put(store, KEY, JSON.stringify({ v: VERSION, full: +s.full.toFixed(6), t: Math.round(s.t), on: on ? 1 : 0,
      dirt: s.dirt.map(function (x) { return +x.toFixed(6); }), tired: +s.tired.toFixed(6), nap: Math.round(s.nap),
      starveAt: Math.round(s.starveAt), filthAt: Math.round(s.filthAt), sickAt: Math.round(s.sickAt), wellAt: Math.round(s.wellAt), soothed: s.soothed,
      sickPet: s.sickPet, sickTr: s.sickTr < 0 ? -1 : +s.sickTr.toFixed(6), shed: +s.shed.toFixed(6), trBak: s.trBak,
      wishDay: s.wishDay, wish: s.wish, wishDone: s.wishDone }));
  }

  return { KEY: KEY, BAD_KEY: BAD_KEY, VERSION: VERSION, UP: UP, load: load, save: save };
});
