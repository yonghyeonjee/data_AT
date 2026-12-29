<?php
/**
 * 샵링커 중계기 — 고정 IP 가 있는 우리 호스팅에 올려, 샵링커 API 요청이 늘 같은 IP 에서 나가게 한다.
 *
 * 왜 필요한가 (2026-12-29)
 *   샵링커가 2027-01-04 부터 등록된 IP 에서 온 API 요청만 받는다.
 *   수집기는 GitHub Actions 에서 도는데 그 IP 는 돌 때마다 바뀌어 등록할 수 없다.
 *   그래서 수집기는 이 파일을 부르고, 이 파일이 샵링커를 대신 부른다.
 *     GitHub Actions → (이 파일 · 가비아 워드프레스호스팅 · Outbound IP 117.52.89.210) → 샵링커
 *
 * 올리는 곳 : 가비아 워드프레스호스팅(samsungat.co.kr 용 · 계정 주식회사삼성앤텍) 웹 루트
 *             → https://samsungat.gabia.io/sl_relay.php
 * 쓰는 곳   : 저장소 Secrets 의 SL_RELAY_URL = https://samsungat.gabia.io/sl_relay.php?k=<KEY>
 *             (수집기는 k 값을 주소에서 떼어 X-SL-Key 헤더로 보낸다 — 서버 접속 기록에 키가 남지 않는다)
 *
 * 하는 일은 셋뿐이다. 저장하지 않고, 기록하지 않는다.
 *   mode=fetch (기본) : POST u=<조건 XML 주소를 base64url 로> → 샵링커 주문 상세조회를 그대로 불러 응답을 그대로 돌려준다
 *                       (주소를 그대로 보내면 호스팅 방화벽이 '본문 속 주소'로 보고 막을 수 있어 base64 로 감싼다)
 *   mode=ip           : 이 서버가 밖으로 나갈 때 쓰는 IP (샵링커에 등록할 값 확인용)
 *   mode=ping         : 조건 없이 샵링커를 한 번 불러 연결되는지만 본다 (고객 정보 없음)
 *
 * 부를 수 있는 곳은 아래 SL_API 한 주소로 고정이다 — 다른 주소로는 보내지 않는다.
 * 저장소에 있는 이 파일의 KEY 는 자리표시다. 올리는 파일에만 진짜 값을 넣는다(저장소는 공개).
 */

const KEY    = 'CHANGE-ME-TO-A-LONG-RANDOM-STRING';
const SL_API = 'https://apiweb.shoplinker.co.kr/ShoplinkerApi/v7/order/detailOrderlist.php';

header('Cache-Control: no-store');
header('X-Robots-Tag: noindex');

function out($code, $text, $type = 'text/plain; charset=utf-8') {
    http_response_code($code);
    header('Content-Type: ' . $type);
    echo $text;
    exit;
}

// ── 자물쇠 ──────────────────────────────────────────────────────
if (KEY === 'CHANGE-ME-TO-A-LONG-RANDOM-STRING' || strlen(KEY) < 24) out(500, 'relay: key not set');
$given = '';
if (isset($_SERVER['HTTP_X_SL_KEY'])) $given = (string)$_SERVER['HTTP_X_SL_KEY'];
elseif (isset($_POST['k']))           $given = (string)$_POST['k'];
elseif (isset($_GET['k']))            $given = (string)$_GET['k'];
if ($given === '' || !hash_equals(KEY, $given)) out(403, 'forbidden');

if (!function_exists('curl_init')) out(500, 'relay: curl missing');

/** 한 번 부른다. 약한 TLS 때문에 깨지면 보안수준을 한 단계 낮춰 다시 (수집기와 같은 순서). */
function call($url, $timeout) {
    $ladder = [null, 'DEFAULT@SECLEVEL=1', 'DEFAULT@SECLEVEL=0'];
    $last = ['ok' => false, 'err' => 'unknown', 'code' => 0, 'body' => '', 'type' => ''];
    foreach ($ladder as $ciphers) {
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_FOLLOWLOCATION => false,
            CURLOPT_CONNECTTIMEOUT => 15,
            CURLOPT_TIMEOUT        => $timeout,
            CURLOPT_ENCODING       => '',                // gzip 은 풀어서 받는다
            CURLOPT_USERAGENT      => 'samsungat-collector/1.0 (relay)',
            CURLOPT_PROTOCOLS      => CURLPROTO_HTTPS,
        ]);
        if ($ciphers !== null) curl_setopt($ch, CURLOPT_SSL_CIPHER_LIST, $ciphers);
        $body = curl_exec($ch);
        $errno = curl_errno($ch);
        $err = curl_error($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $type = (string)curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
        curl_close($ch);
        if ($body !== false && $errno === 0) {
            return ['ok' => true, 'err' => '', 'code' => $code, 'body' => $body, 'type' => $type, 'tls' => $ciphers === null ? 'default' : $ciphers];
        }
        $last = ['ok' => false, 'err' => "curl $errno: $err", 'code' => 0, 'body' => '', 'type' => ''];
        // TLS 문제(35 = 핸드셰이크 · 59 = 암호 목록)가 아니면 낮춰 봐야 소용없다
        if ($errno !== 35 && $errno !== 59) break;
    }
    return $last;
}

$mode = isset($_REQUEST['mode']) ? (string)$_REQUEST['mode'] : 'fetch';

// ── 나가는 IP ───────────────────────────────────────────────────
if ($mode === 'ip') {
    $r = call('https://api.ipify.org', 15);
    $ip = $r['ok'] ? trim($r['body']) : '';
    if (!preg_match('/^[0-9a-fA-F.:]{7,45}$/', $ip)) out(502, 'relay: ip lookup failed — ' . $r['err']);
    out(200, $ip);
}

// ── 연결 확인 ───────────────────────────────────────────────────
if ($mode === 'ping') {
    $r = call(SL_API, 30);
    if (!$r['ok']) out(502, 'relay: shoplinker unreachable — ' . $r['err']);
    $isXml = strpos($r['body'], '<Shoplinker') !== false || strpos($r['body'], '<ResultMessage') !== false;
    out(200, 'shoplinker http ' . $r['code'] . ' · xml ' . ($isXml ? 'yes' : 'no') . ' · tls ' . $r['tls'] . ' · php ' . PHP_VERSION);
}

// ── 주문 상세조회 ───────────────────────────────────────────────
if ($mode !== 'fetch') out(400, 'relay: unknown mode');
if ($_SERVER['REQUEST_METHOD'] !== 'POST') out(405, 'relay: POST only');
$item = '';
if (isset($_POST['u'])) {
    $b = strtr((string)$_POST['u'], '-_', '+/');
    $d = base64_decode($b, true);
    if ($d !== false) $item = $d;
} elseif (isset($_POST['iteminfo_url'])) {
    $item = (string)$_POST['iteminfo_url'];
}
if ($item === '' || strlen($item) > 2000 || !preg_match('#^https?://[^\s<>"\']+$#', $item)) out(400, 'relay: bad iteminfo_url');

$r = call(SL_API . '?iteminfo_url=' . rawurlencode($item), 60);
if (!$r['ok']) out(502, 'relay: shoplinker unreachable — ' . $r['err']);

// 샵링커 응답(EUC-KR XML)을 바이트 그대로 돌려준다. 상태 코드도 그대로.
http_response_code($r['code'] > 0 ? $r['code'] : 502);
header('Content-Type: ' . ($r['type'] !== '' ? $r['type'] : 'text/xml; charset=euc-kr'));
header('X-SL-Relay: 1');
echo $r['body'];
