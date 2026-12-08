# 데이터센터 새 문의 알림 (윈도우 프로그램)
# 상담센터 사이드바 [새 문의 알림] > [윈도우 프로그램 설치 파일 받기] 로 받은 설치 파일이
# 이 파일을 %APPDATA%\DatacenterNotify 에 내려받고, 같은 폴더에 token.txt(이 PC 전용 연결값)와
# 시작 프로그램 바로가기(DatacenterNotify.lnk)를 만든다. 윈도우가 켜지면 같이 켜져 20초마다 새 문의를 확인한다.
# 알림에는 가린 이름(김○○) · 문의 경로 · 관심 품목 · 담당만 나온다. 누르면 상담센터에서 그 문의가 열린다.
# 끄려면 상담센터 [새 문의 알림] 에서 이 PC 를 [해제] — 다음 확인 때 시작 프로그램에서 스스로 빠지고 꺼진다.

$ErrorActionPreference = 'Continue'
$Dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$SB    = 'https://wdahskrcpjooqhwwxjiu.supabase.co'
$KEY   = 'sb_publishable_O74WxjCsacx4G7Dtemgvlw_M9_6VtlW'
$SITE  = 'https://db.samsungat.co.kr'
$APPID = 'SamsungAT.Datacenter.Notify'
$PSAPP = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
$EVERY = 20

# 두 번 켜지지 않게
$mtx = New-Object System.Threading.Mutex($false, 'Local\DatacenterNotify')
if (-not $mtx.WaitOne(0)) { exit }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$tokFile = Join-Path $Dir 'token.txt'
if (-not (Test-Path $tokFile)) { exit }
$TOKEN = (Get-Content $tokFile -TotalCount 1).Trim()
$Startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'DatacenterNotify.lnk'

# 알림 위에 보일 이름과 아이콘 (현재 사용자 레지스트리만 · 관리자 권한 필요 없음)
try {
  $ico = Join-Path $Dir 'icon.ico'
  if (-not (Test-Path $ico)) { Invoke-WebRequest -UseBasicParsing -Uri "$SITE/favicon.ico" -OutFile $ico -TimeoutSec 15 }
  $reg = "HKCU:\Software\Classes\AppUserModelId\$APPID"
  if (-not (Test-Path $reg)) { New-Item -Path $reg -Force | Out-Null }
  New-ItemProperty -Path $reg -Name DisplayName -Value '데이터센터 새 문의' -PropertyType String -Force | Out-Null
  if (Test-Path $ico) { New-ItemProperty -Path $reg -Name IconUri -Value $ico -PropertyType String -Force | Out-Null }
} catch {}

[void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
[void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
$script:UseApp = $APPID

function X([string]$s) { [Security.SecurityElement]::Escape([string]$s) }

function Show-Toast([string]$title, [string]$body, [string]$url) {
  $u = X $url
  $xml = "<toast activationType=`"protocol`" launch=`"$u`" duration=`"long`">" +
         "<visual><binding template=`"ToastGeneric`"><text>$(X $title)</text><text>$(X $body)</text></binding></visual>" +
         "<actions><action content=`"열기`" activationType=`"protocol`" arguments=`"$u`"/></actions></toast>"
  try {
    $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
    $doc.LoadXml($xml)
    $t = [Windows.UI.Notifications.ToastNotification]::new($doc)
    try { [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($script:UseApp).Show($t) }
    catch { $script:UseApp = $PSAPP; [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($PSAPP).Show($t) }
  } catch {}
}

# 첫 알림이 우리 이름으로 안 떴으면(알림 센터에 없음) 이 PC 에서는 PowerShell 이름으로 띄운다
function Test-OwnName {
  Start-Sleep -Seconds 2
  try {
    $n = [Windows.UI.Notifications.ToastNotificationManager]::History.GetHistory($APPID).Count
    if ($n -lt 1) { $script:UseApp = $PSAPP; return $false }
  } catch { $script:UseApp = $PSAPP; return $false }
  return $true
}

function Get-Feed {
  $body = '{"p_token":"' + $TOKEN + '"}'
  Invoke-RestMethod -Method Post -Uri "$SB/rest/v1/rpc/fn_notify_feed" `
    -Headers @{ apikey = $KEY; Authorization = "Bearer $KEY" } `
    -ContentType 'application/json' -Body $body -TimeoutSec 15
}

$first = Join-Path $Dir 'first.txt'
while ($true) {
  try {
    $r = Get-Feed
    if ($r.gone) {
      Show-Toast '데이터센터 알림 연결이 해제되었습니다' '이 PC 에는 새 문의 알림이 더 이상 오지 않습니다.' "$SITE/store"
      if (Test-Path $Startup) { Remove-Item $Startup -Force -ErrorAction SilentlyContinue }
      break
    }
    if (Test-Path $first) {
      Remove-Item $first -Force -ErrorAction SilentlyContinue
      $who = if ($r.scope -eq 'all') { '매장 전체 문의' } else { "$($r.staff) 프로님 문의" }
      $title = '데이터센터 알림이 연결되었습니다'
      $msg = "$who 가 들어오면 여기에 알림이 뜹니다."
      Show-Toast $title $msg "$SITE/store"
      if (-not (Test-OwnName)) { Show-Toast $title $msg "$SITE/store" }
    }
    if ($r.test) {
      $who = if ($r.scope -eq 'all') { '매장 전체 문의' } else { "$($r.staff) 프로님 문의" }
      Show-Toast '데이터센터 알림 시험' "알림이 잘 옵니다 · $who 가 들어오면 이렇게 뜹니다." "$SITE/store"
    }
    foreach ($it in @($r.items)) {
      if ($null -eq $it) { continue }
      $name = if ($it.name) { "$($it.name) 고객" } else { '이름 없는 고객' }
      $who2 = if ($it.mine) { '내 담당' } elseif ($it.handler) { "담당 $($it.handler)" } else { '미배정' }
      $parts = @($it.src, $it.item, $who2, $it.at) | Where-Object { $_ }
      Show-Toast "새 문의 · $name" ($parts -join ' · ') "$SITE/store?c=$($it.id)"
      Start-Sleep -Milliseconds 400
    }
    if ($r.more -gt 0) { Show-Toast "새 문의 $($r.more)건 더" '상담센터에서 확인하세요.' "$SITE/store" }
  } catch {
    # 인터넷이 잠깐 끊긴 것 등은 다음 확인 때 다시 한다
  }
  Start-Sleep -Seconds $EVERY
}
