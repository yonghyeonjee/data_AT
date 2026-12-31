// 특정기간 할인(삼세페 7개월 50%) 대상 모델 목록 → quote/half_models.js  (구독 견적서 /quote/sheet/ 를 따로 열어 직접 입력할 때 씀 · /quote/ 입력 화면은 요금표의 sp 값을 바로 읽는다)
// 실행: node tools/quote/half_models.mjs <DPS 판매 수집기의 outputs/playwriter/구독모델/sub_model.json>
import fs from 'node:fs';
const src = process.argv[2]; if (!src) { console.error('sub_model.json 경로가 필요합니다'); process.exit(1); }
const j = JSON.parse(fs.readFileSync(src, 'utf8').replace(/^\uFEFF/, '')), rows = Array.isArray(j) ? j : j.rows || j.items || [];
const all = new Set(), m = {}; for (const r of rows) { all.add(r.model); if (r.special_rate > 0 && r.special_months > 0) m[r.model] = [Number(r.special_rate), Number(r.special_months)]; }
if (all.size < 500) { console.error('모델 수가 너무 적습니다: ' + all.size); process.exit(1); }
const g = {}; for (const [k, v] of Object.entries(m)) (g[v.join('/')] ||= []).push(k);
const day = fs.statSync(src).mtime.toLocaleDateString('sv');
fs.writeFileSync(new URL('../../quote/half_models.js', import.meta.url), `/* tools/quote/half_models.mjs 가 만든 파일 — 손으로 고치지 않는다 · DPS 구독모델조회 ${day} */\nwindow.HALF_MODELS=${JSON.stringify({ at: day, all: all.size, n: Object.keys(m).length, g: Object.fromEntries(Object.entries(g).map(([k, v]) => [k, v.sort().join(' ')])) })};\n`);
console.log(`모델 ${all.size} · 대상 ${Object.keys(m).length} · ${Object.entries(g).map(([k, v]) => k + ' ' + v.length).join(', ')}`);
