// 雲朵外觀：輪廓、鼓包、臉。身體物理、大腦、手勢都是捏捏史萊姆 fun-v2.68（5ff4c12）的原樣，這裡只管「長得像雲」。
// 座標單位是 R（身體半徑），y 向下。改雲的長相只要改 PUFFS、FLOOR 和 LOOK。
(function () {
  // 前五個是看得到的鼓包（上緣，大小不同、不對稱）；後兩個是墊在下面的底，讓下緣圓滑偏平
  const PUFFS = [
    { x: -.90, y: .24, r: .33 },
    { x: -.56, y: -.20, r: .40 },
    { x: .08, y: -.50, r: .53 },
    { x: .66, y: -.12, r: .37 },
    { x: .93, y: .28, r: .30 },
    { x: -.36, y: .22, r: .46, base: 1 },
    { x: .36, y: .22, r: .46, base: 1 },
  ];
  const FLOOR = .60;
  const LOOK = { blush: '242,176,178', podAmp: .28, podSig: .36, mood: .2, crisp: .4 };
  function make(seed) {
    let x = Math.round(seed) * 9301 + 49297; const rnd = () => { x = (x * 9301 + 49297) % 233280; return x / 233280; };
    const flip = seed % 2 ? 1 : -1;   // 種子單雙決定大鼓包在哪一邊，其餘只微微變
    const ps = PUFFS.map(p => ({ x: flip * p.x, y: p.y + (p.base ? 0 : (rnd() - .5) * .05), r: p.r * (p.base ? 1 : .97 + .06 * rnd()), base: p.base }));
    const n = 720, raw = new Float64Array(n), tab = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      const a = i / n * 2 * Math.PI, c = Math.cos(a), s = Math.sin(a); let best = .3;
      for (const p of ps) { const b = c * p.x + s * p.y, q = b * b - (p.x * p.x + p.y * p.y - p.r * p.r); if (q > 0) best = Math.max(best, b + Math.sqrt(q)); }
      raw[i] = s > 0 ? Math.min(best, FLOOR / s) : best;
    }
    let area = 0;   // 角度上磨圓一點：鼓包之間的凹不要變成尖角，外圈粒子才不會打架；上緣再把凹凸加強（crisp），因為物理和遮罩的模糊會吃掉一些
    for (let i = 0; i < n; i++) { let v = 0, w = 0; for (let k = -14; k <= 14; k++) { const g = Math.exp(-k * k / 50); v += g * raw[(i + k + n) % n]; w += g; } v /= w; let u = 0, z = 0; for (let k = -60; k <= 60; k += 2) { const g = Math.exp(-k * k / 1600); u += g * raw[(i + k + n) % n]; z += g; } tab[i] = v + (Math.sin(i / n * 2 * Math.PI) < .15 ? LOOK.crisp * (v - u / z) : 0); area += tab[i] * tab[i]; }
    const k = .98 / Math.sqrt(area / n);   // 面積對齊原本的史萊姆，手感才不會因為換外形變大變小
    const puffs = ps.map(p => ({ x: p.x * k, y: p.y * k, r: p.r * k, base: p.base }));
    return { r: a => { let u = a / (2 * Math.PI) * n; u = ((u % n) + n) % n; const i = Math.floor(u), f = u - i; return (tab[i % n] * (1 - f) + tab[(i + 1) % n] * f) * k; }, puffs, k };
  }
  // 六種樣子：0 麻糬、1 雲霧、2 夜燈、3 繪本、4 晚霞、5 紙雕。網址加 ?look=2 換
  const look = Math.max(0, Math.min(5, parseInt(new URLSearchParams(location.search).get('look')) || 0));
  window.Cloud = { make, LOOK, look, shape: null, mx: 0, my: 0, anchors: [] };
})();
