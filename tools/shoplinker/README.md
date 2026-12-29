# 샵링커 자동 수집

샵링커 주문 상세조회 API 를 하루 두 번 읽어 Supabase `core.orders` 에 넣습니다.
구글시트도, 대시보드 GAS 도 거치지 않습니다.

| 파일 | 역할 |
|---|---|
| `collect.mjs` | 수집기 본체. 조회 → 파싱 → Supabase RPC 적재 |
| `../../.github/workflows/shoplinker-sync.yml` | 정기 수집 (13:10 · 23:10 KST) |
| `../../.github/workflows/shoplinker-backfill.yml` | 과거분 채우기 (수동 실행) |
| `check-freshness.mjs` + `../../.github/workflows/data-freshness.yml` | 원천 7개 적재 점검 (평일 10시). 지연·미적재가 있으면 실패 → GitHub 이 메일 알림 |
| `sl_req.php` | GAS 를 대체할 조건 XML 응답기 (선택 · 아직 안 씀) |
| `sl_relay.php` | **고정 IP 중계기** — 가비아 호스팅에 올려 샵링커 요청이 늘 같은 IP 에서 나가게 한다 (7번) |

---

## 1. 처음 한 번 — 저장소 Secrets 4개

GitHub → 저장소 → Settings → Secrets and variables → Actions → **New repository secret**

| 이름 | 값 |
|---|---|
| `SL_CUSTOMER_ID` | 샵링커 고객사 코드 |
| `SL_REQ_URL` | 조건 XML 을 응답하는 주소 (기존 GAS 웹앱의 `/exec` 주소) |
| `SUPABASE_URL` | `https://<프로젝트>.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY` | Supabase → Settings → API → **service_role** 키 |

> `service_role` 키는 모든 권한을 가집니다. **Secrets 에만** 두고, 코드·이슈·로그 어디에도 붙여넣지 마세요.
> 유출되면 Supabase 대시보드에서 즉시 재발급하세요.

## 2. 점검

Actions → **샵링커 정기 수집** → Run workflow → `selftest` 체크 → 실행.

세 줄이 다 ✓ 면 준비 끝입니다.

```
① 조건 XML 주소 확인   ✓
② 샵링커가 그 주소를 읽을 수 있는지  ✓
③ Supabase 연결        ✓
```

②에서 `could not open` 이 나오면 샵링커 서버가 그 주소를 못 읽는 것입니다. `SL_REQ_URL` 을 바꿔야 합니다.

## 3. 과거분 채우기

Actions → **샵링커 과거분 채우기** → `start` = `202512` → 실행.
2025-12 부터 한 달씩 과거로 내려가며, 주문이 0건인 달이 2번 연속되면 스스로 멈춥니다.

먼저 `dry` 를 켜고 한 번 돌려 건수만 확인한 뒤, 실제 적재를 권합니다.

## 4. 왜 이렇게 만들었나 (2026-09-03 조사)

두 가지 외부 제약 때문에 구조가 이 모양입니다. 나중에 누가 "왜 Supabase 에서 바로 안 부르지?" 하고
다시 시도하지 않도록 남깁니다.

**① 샵링커 API 서버의 TLS 가 낡았습니다.**
`apiweb.shoplinker.co.kr` 의 HTTPS 는 취약한 DH 파라미터를 씁니다.

| 런타임 | 결과 |
|---|---|
| Deno (Supabase Edge Function) | `received fatal alert: HandshakeFailure` |
| OpenSSL 3.x (Postgres `http`) | `dh key too small` |
| Java (기존 GAS) | 연결됨 |
| Node (이 수집기) | 보안수준을 낮추면 연결됨 |

그래서 Supabase 안에서는 HTTPS 로 붙을 수 없고, Node 를 쓸 수 있는 GitHub Actions 로 왔습니다.
`collect.mjs` 는 기본값 → `SECLEVEL=1` → `SECLEVEL=0` 순으로 물러나며, **성공한 단계를 로그에 찍습니다.**
샵링커가 TLS 를 고치면 로그가 저절로 "기본값" 으로 돌아옵니다.

**② 샵링커 서버는 `*.supabase.co` 를 읽지 못합니다.**
이 API 는 조회 조건을 쿼리스트링이 아니라 "XML 문서의 URL"(`iteminfo_url`)로 받고,
샵링커 서버가 그 주소를 직접 가져갑니다. 그런데

| 주소 | 샵링커가 읽나 |
|---|---|
| `script.google.com/macros/s/…/exec` | O |
| `raw.githubusercontent.com` | O |
| `*.supabase.co` (functions · storage · rest 모두) | **X** — `could not open XML input` |

그래서 조건 XML 응답만 기존 GAS 웹앱에 남겼습니다. 그 GAS 에는 **로직이 없습니다** — 받은
쿼리를 XML 로 되돌려주는 15줄짜리 `doGet` 뿐입니다. 시트도 읽지 않고 외부 호출도 하지 않아
GAS 실행 시간·호출 할당량에 걸릴 일이 없습니다.

## 5. GAS 마저 없애기 (선택, 언제든)

> **2026-12-29 바로잡음** — 지금 `samsungat.co.kr` 주소는 홈페이지 제작사(맑음) 서버(211.233.50.235)로 연결돼 있어
> 우리가 파일을 올릴 수 없습니다. 우리가 올릴 수 있는 곳은 가비아 워드프레스호스팅 `https://samsungat.gabia.io/` 입니다(7번).
> 아래 절차를 쓰려면 주소를 그쪽으로 바꿔 읽으세요. 샵링커가 `gabia.io` 주소를 읽는지는 아직 확인하지 않았습니다.

`samsungat.co.kr` 이 Apache + PHP 로 돌고 있고, **샵링커가 이 도메인을 읽을 수 있는 것을 확인했습니다**
(https / http 둘 다 O). 그래서 같은 폴더의 `sl_req.php` 를 그 서버에 올리기만 하면 GAS 는 완전히 빠집니다.

1. `sl_req.php` 의 `KEY` 를 긴 임의 문자열로 바꾼다
2. `https://samsungat.co.kr/sl_req.php` 로 업로드
3. 저장소 Secrets 의 `SL_REQ_URL` 을 `https://samsungat.co.kr/sl_req.php?k=<그 KEY>` 로 변경
4. Actions → 정기 수집 → `selftest` 로 ✓ 확인
5. GAS 프로젝트 `shoplinker_api_input` 의 트리거를 끄고 배포를 보관 처리

AWS 를 붙이지 않아도 됩니다. 이 서버가 이미 조건만 만족합니다.

## 6. 알아둘 것 — 보안

- **이 API 는 고객사 코드 외에 인증이 없습니다.** 임의의 클라우드 IP에서 그 코드만으로 조회가
  됐습니다(2027-01-04 부터는 IP 허용 목록이 생깁니다 — 7번). 즉 코드가 새면 주문자 이름·연락처·주소가 통째로 노출됩니다.
  → `SL_CUSTOMER_ID` 는 **공개 저장소에 절대 커밋하지 말고** Secrets 로만 두세요.
  → 샵링커에 ㉠ API 키 발급 ㉡ IP 허용목록 ㉢ DH 파라미터 2048bit 이상 교체를 요청할 가치가 있습니다.
- 조회 응답에 주문자 실명·휴대폰·주소가 들어옵니다. 워크플로 로그에 원문을 출력하지 마세요
  (현재 수집기는 건수만 찍습니다).

## 7. 고정 IP 중계 (2026-12-29 · 샵링커 IP 허용 목록)

**샵링커가 2027-01-04 부터 미리 등록한 IP 에서 온 API 요청만 받습니다.** (관리자 웹은 해당 없음)
수집기는 GitHub Actions 에서 도는데, 그 IP 는 돌 때마다 바뀌고 범위가 수천 개라 등록할 수 없습니다.
그래서 고정 IP 가 있는 우리 호스팅에 중계 파일을 하나 두고, 수집기는 그 파일을 부릅니다.

```
GitHub Actions (collect.mjs)  →  https://samsungat.gabia.io/sl_relay.php  →  샵링커 API
                                  가비아 워드프레스호스팅 · Outbound IP 117.52.89.210 (샵링커에 등록할 값)
```

| 확인한 것 (2026-12-29) | 결과 |
|---|---|
| GitHub Actions | 고정 IP 없음 (`api.github.com/meta` 의 actions 범위 7천여 개) |
| `db.samsungat.co.kr` (GitHub Pages) | 정적 파일만 — 바깥으로 요청을 못 보냄 |
| Supabase DB / Edge Function | 나가는 IP 가 고정이라고 보장되지 않음 (Supabase 문서) |
| `samsungat.co.kr` (맑음 서버) | 우리가 파일을 올릴 수 없음 |
| 가비아 워드프레스호스팅 (계정 주식회사삼성앤텍 · `samsungat.gabia.io`) | 관리콘솔에 **Outbound IP 117.52.89.210** 표기 · 쓰는 곳 없는 빈 호스팅 · PHP 7.4 |
| 샵링커 TLS | 지금은 기본 설정으로 붙음(TLS 1.3) — 4번의 약한 DH 문제는 사라짐 |

**`sl_relay.php` 가 하는 일** — 키가 맞는 요청만 받아, 샵링커 주문 상세조회 **한 주소로만** 대신 요청하고 응답(EUC-KR XML)을
바이트 그대로 돌려줍니다. 저장·기록은 하지 않습니다. `mode=ip` 는 나가는 IP, `mode=ping` 은 샵링커 연결만 확인합니다.
저장소의 파일은 `KEY` 가 자리표시입니다 — **진짜 키가 든 파일은 저장소 밖에 두고 호스팅에만 올립니다**(저장소가 공개).

**켜는 순서**

1. `sl_relay.php` 의 `KEY` 를 긴 임의 문자열(24자 이상)로 바꿔 호스팅 웹 루트에 FTP 로 올린다
   (가비아 관리콘솔 › 워드프레스호스팅 › 접속 허용 IP 에 올리는 PC 의 IP 를 먼저 등록)
2. 저장소 Secrets 에 `SL_RELAY_URL` = `https://samsungat.gabia.io/sl_relay.php?k=<그 KEY>`
3. Actions → 샵링커 정기 수집 → `selftest` — 맨 위 `⓪ 고정 IP 중계` 줄에 나가는 IP 와 샵링커 연결이 찍힌다
4. 그 IP 를 샵링커에 등록 요청 (2027-01-03 까지 안내 메일에 회신)

**2026-12-29 켠 기록**

- 올리는 자리: SFTP(포트 22 · ID `samsungat` · 주소 `117.52.89.210`) 로그인 폴더 안의 바로가기 `www_root` (웹 루트). 로그인 폴더 자체는 쓰기 불가.
  가비아 관리콘솔 › 보안 › 호스팅 › FTP/SFTP/SSH 접속 설정에서 SFTP/SSH · 기한 · 접속 허용 IP 를 먼저 저장한다. ssh 명령은 막혀 있어 `sftp` 로만 올린다.
- 확인: 키 없이 열면 `forbidden`(403) · `mode=ip` = `117.52.89.210` · `mode=ping` = `shoplinker http 200` · Actions `selftest` #607 통과.
- 이 호스팅 방화벽은 User-Agent 에 `collector` 같은 봇 낱말이 있으면 `errdoc.gabia.io/403.html` 로 넘긴다(302).
  수집기는 `Mozilla/5.0 (compatible; samsungat-sync/1.0)` 로 보낸다 — 로그에 `unexpected redirect` 가 보이면 이것부터 의심.

**수집기 동작**

- `SL_RELAY_URL` 이 없으면 예전처럼 샵링커를 직접 부른다.
- 있으면 중계로 부른다. 키(`k`)는 주소에서 떼어 헤더·본문으로 보내므로 서버 접속 기록에 남지 않는다.
  조건 XML 주소(고객사 코드가 들어 있음)도 본문에 base64 로 감싸 보낸다.
- 중계가 응답하지 않으면(연결 실패 · 404 · 5xx) 로그에 `⚠ 중계 실패` 를 찍고 직접 호출로 대신한다 —
  2027-01-04 뒤에는 직접 호출이 막히므로 그때는 수집이 실패로 끝난다. `SL_RELAY_STRICT=1` 이면 대신하지 않는다.
- 키가 틀리면(403) 대신하지 않고 바로 실패한다.

**IP 가 바뀌면** (호스팅 이전 · 상품 변경) 샵링커에 다시 등록해야 합니다. `selftest` 의 ⓪ 줄로 지금 IP 를 볼 수 있습니다.
호스팅 만기 2027-09-17.

### 예전 구글 시트 수집(GAS)도 같은 중계를 쓴다 (2026-12-29)

Apps Script 프로젝트 `shoplinker_api_input` 의 `slSyncAll`(예전 구글 시트 `shoplinker` 탭을 채우는 수집)도 구글에서 샵링커를 직접 불렀습니다.
`fetchRaw_` 를 고쳐 **스크립트 속성 `SL_RELAY_URL`** 이 있으면 이 중계로 나가게 했습니다 (값은 Secrets 의 `SL_RELAY_URL` 과 같음 · 코드에는 키 없음).

- 고친 부분 사본: `gas_relay_patch.gs` (전체 코드는 고객사 코드가 들어 있어 저장소에 없습니다)
- 점검: 편집기에서 `slRelayCheck` 실행 → ① 나가는 IP ② 중계 → 샵링커 ③ 주문 조회 한 번 (중계 1회 · 직접 0회)
- 수집은 매일 00시 한 번 (`SL.TRIGGER_HOURS = [0]` · 바꾸면 `slInstallTriggers` 를 다시 실행)
- `shoplinker_log` 시트의 DONE 줄 비고에 `중계 N회 · 직접 N회` — 직접이 0 이 아니면 중계가 죽은 것
- 구글에서 보낸 요청은 호스팅 방화벽을 통과합니다 (확인함)
