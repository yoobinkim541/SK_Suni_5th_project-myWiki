#!/usr/bin/env bash
# myWiki API named tunnel(api.mywiki.pe.kr)을 systemd 유닛 cloudflared-mywiki 로 설치·기동한다.
# 재부팅 시 자동 기동, 프로세스가 죽으면 5초 뒤 재시작(Restart=always)하므로 크론 워치독은 필요 없다.
# 여러 번 실행해도 된다: 유닛 파일을 갱신하고 daemon-reload 후 enable·restart 한다.
#
# 사전 준비(VM에 1회, 레포에는 없음): ~/.cloudflared/cert.pem, mywiki-api 터널 생성 +
# route dns 완료, ~/.cloudflared/mywiki-api-config.yml에 tunnel id/credentials-file/ingress 기록.
#
# 실행: bash ~/projects/myWiki/deploy/install_cloudflared_service.sh   (sudo 권한 필요)
# 확인: systemctl status cloudflared-mywiki / journalctl -u cloudflared-mywiki -f
set -euo pipefail

UNIT="cloudflared-mywiki"
SRC="$(cd "$(dirname "$0")" && pwd)/$UNIT.service"
CONFIG="$HOME/.cloudflared/mywiki-api-config.yml"
LEGACY_PID="$HOME/.local/state/mywiki/cloudflared.pid"

[ -f "$CONFIG" ] || { echo "터널 설정이 없습니다: $CONFIG" >&2; exit 1; }
command -v cloudflared >/dev/null || { echo "cloudflared 가 설치되어 있지 않습니다" >&2; exit 1; }

# 예전 워치독(nohup)이 띄운 프로세스가 남아 있으면 같은 터널에 커넥터가 둘이 되므로 내린다.
if [ -f "$LEGACY_PID" ]; then
    pid="$(cat "$LEGACY_PID")"
    if kill -0 "$pid" 2>/dev/null && grep -q "mywiki-api-config.yml" "/proc/$pid/cmdline" 2>/dev/null; then
        echo "예전 워치독 프로세스 $pid 종료"
        kill "$pid"
    fi
    rm -f "$LEGACY_PID"
fi

sudo install -m 644 "$SRC" "/etc/systemd/system/$UNIT.service"
sudo systemctl daemon-reload
sudo systemctl enable "$UNIT"
sudo systemctl restart "$UNIT"
systemctl is-active "$UNIT"
