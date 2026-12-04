#!/bin/bash
# mywiki-db: Supabase 클라우드 대신 쓰는 단일 컨테이너.
# Postgres(supabase/postgres) + PostgREST + Auth(GoTrue) + Storage를 띄우고 Caddy가 :8000에서
# /rest/v1, /auth/v1, /storage/v1 경로로 나눠 준다. 그래서 백엔드는 SUPABASE_URL 등 env만 바꾸면 붙는다.
#
#   mywiki-db run                 컨테이너 기본 명령
#   mywiki-db backend-env [host]  백엔드 .env에 넣을 SUPABASE_* 줄 출력 (host 기본값 mywiki-db)
#   mywiki-db anon-key            프론트 VITE_SUPABASE_ANON_KEY 값 출력
#   mywiki-db health              헬스체크
set -euo pipefail

SECRETS=/etc/postgresql-custom/mywiki-secrets.env
SCHEMA_DIR=/opt/mywiki-db/schema
DB_ADDR=127.0.0.1:5432/postgres

# 비밀값은 첫 기동 때 만들어 설정 볼륨에 둔다 — 이미지와 레포에는 들어가지 않는다.
if [ ! -s "$SECRETS" ]; then
	(umask 077 && node /opt/mywiki-db/gen-secrets.js >"$SECRETS.tmp" && mv "$SECRETS.tmp" "$SECRETS")
fi
set -a
. "$SECRETS"
set +a

case "${1:-run}" in
backend-env)
	host="${2:-mywiki-db}"
	echo "SUPABASE_URL=http://$host:8000"
	echo "SUPABASE_SERVICE_ROLE_KEY=$SERVICE_ROLE_KEY"
	echo "SUPABASE_SECRET_KEY=$SERVICE_ROLE_KEY"
	echo "SUPABASE_JWKS_URL=http://$host:8000/auth/v1/.well-known/jwks.json"
	exit 0
	;;
anon-key)
	echo "$ANON_KEY"
	exit 0
	;;
health)
	pg_isready -q -h 127.0.0.1 -U supabase_admin -d postgres
	curl -fsS -o /dev/null http://127.0.0.1:9999/health
	curl -fsS -o /dev/null http://127.0.0.1:5000/status
	curl -fsS -o /dev/null -H "apikey: $ANON_KEY" http://127.0.0.1:8000/rest/v1/
	exit 0
	;;
run) ;;
*)
	echo "알 수 없는 명령: $1 (run | backend-env [host] | anon-key | health)" >&2
	exit 2
	;;
esac

export JWT_EXP="${JWT_EXP:-3600}" PGPASSWORD="$POSTGRES_PASSWORD"
PUBLIC_URL="${PUBLIC_URL:-http://localhost:8000}"
mkdir -p /var/lib/storage
chown postgres:postgres /var/lib/storage

pids=()
stop() {
	trap - TERM INT
	# 게이트웨이·서비스를 먼저 내리고 Postgres는 마지막에 fast shutdown 한다.
	for ((i = ${#pids[@]} - 1; i > 0; i--)); do kill -TERM "${pids[i]}" 2>/dev/null || true; done
	kill -INT "${pids[0]}" 2>/dev/null || true
	wait
	exit "${1:-0}"
}
trap stop TERM INT

wait_for() {
	local name=$1
	shift
	for _ in $(seq 1 120); do
		"$@" >/dev/null 2>&1 && return 0
		kill -0 "${pids[0]}" 2>/dev/null || { echo "postgres가 종료됨" >&2; stop 1; }
		sleep 1
	done
	echo "$name 준비 시간 초과" >&2
	stop 1
}

# 1) Postgres — 빈 볼륨이면 supabase/postgres의 initdb 스크립트(역할·auth·storage 스키마)와
#    init/99-mywiki-roles.sql이 먼저 돈다. initdb 중 임시 서버는 TCP를 열지 않으므로 127.0.0.1로 확인한다.
docker-entrypoint.sh postgres -D /etc/postgresql &
pids+=($!)
wait_for postgres pg_isready -q -h 127.0.0.1 -U supabase_admin -d postgres

# 2) Auth(GoTrue) — 시작하면서 auth 스키마 마이그레이션을 직접 돈다.
(
	export GOTRUE_API_HOST=127.0.0.1 GOTRUE_API_PORT=9999
	export GOTRUE_DB_DRIVER=postgres
	export GOTRUE_DB_DATABASE_URL="postgres://supabase_auth_admin:$POSTGRES_PASSWORD@$DB_ADDR"
	export GOTRUE_DB_MIGRATIONS_PATH=/usr/local/etc/auth/migrations
	export API_EXTERNAL_URL="${API_EXTERNAL_URL:-$PUBLIC_URL/auth/v1}"
	export GOTRUE_SITE_URL="${GOTRUE_SITE_URL:-https://mywiki.pe.kr}"
	export GOTRUE_JWT_SECRET="$JWT_SECRET" GOTRUE_JWT_KEYS="$JWT_KEYS" GOTRUE_JWT_EXP="$JWT_EXP"
	export GOTRUE_JWT_AUD=authenticated GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated GOTRUE_JWT_ADMIN_ROLES=service_role
	export GOTRUE_JWT_ISSUER="$API_EXTERNAL_URL"
	# myWiki는 OAuth(구글·깃허브·네이버)만 쓴다. 공급자 설정은 auth.env의 GOTRUE_EXTERNAL_* 로 넣는다.
	export GOTRUE_EXTERNAL_EMAIL_ENABLED="${GOTRUE_EXTERNAL_EMAIL_ENABLED:-false}"
	exec gosu postgres gotrue
) &
pids+=($!)

# 3) Storage — 파일 백엔드(/var/lib/storage 볼륨). 시작하면서 storage 스키마 마이그레이션을 돈다.
(
	cd /app
	export NODE_ENV=production SERVER_HOST=127.0.0.1 SERVER_PORT=5000
	export ANON_KEY SERVICE_KEY="$SERVICE_ROLE_KEY" AUTH_JWT_SECRET="$JWT_SECRET" JWT_JWKS
	export DATABASE_URL="postgres://supabase_storage_admin:$POSTGRES_PASSWORD@$DB_ADDR"
	export STORAGE_BACKEND=file FILE_STORAGE_BACKEND_PATH=/var/lib/storage GLOBAL_S3_BUCKET=stub
	export TENANT_ID=stub REGION=local FILE_SIZE_LIMIT=52428800
	export STORAGE_PUBLIC_URL="$PUBLIC_URL" REQUEST_ALLOW_X_FORWARDED_PATH=true
	exec gosu postgres node dist/start/server.js
) &
pids+=($!)

wait_for auth curl -fsS http://127.0.0.1:9999/health
wait_for storage curl -fsS http://127.0.0.1:5000/status

# 4) myWiki 스키마 — 적용한 파일을 mywiki_meta.applied에 기록하고, 기동할 때마다 남은 파일만
#    이름 순서대로 하나씩(파일 단위 트랜잭션) 적용한다. 빈 DB면 정본 스키마(0000-base.sql)가 먼저 돌고,
#    정본에 이미 들어 있는 마이그레이션(schema-in-base.txt)은 적용한 것으로만 기록한다.
db_sql() { psql -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -U postgres -d postgres "$@"; }
db_sql -c "create schema if not exists mywiki_meta;
	create table if not exists mywiki_meta.applied (name text primary key, applied_at timestamptz not null default now())"
if [ "$(db_sql -tAc "select count(*) from mywiki_meta.applied")" = 0 ]; then
	echo "mywiki-db: 정본 스키마 적용"
	db_sql --single-transaction -f "$SCHEMA_DIR/0000-base.sql" >/dev/null
	{ echo 0000-base.sql; grep -v -E '^\s*(#|$)' /opt/mywiki-db/schema-in-base.txt; } |
		while read -r name; do db_sql -c "insert into mywiki_meta.applied (name) values ('$name')"; done
fi
for f in "$SCHEMA_DIR"/*.sql; do
	name=$(basename "$f")
	[ "$(db_sql -tAc "select count(*) from mywiki_meta.applied where name = '$name'")" = 1 ] && continue
	echo "mywiki-db: 스키마 적용 $name"
	db_sql --single-transaction -f "$f" >/dev/null
	db_sql -c "insert into mywiki_meta.applied (name) values ('$name')"
done
db_sql -c "notify pgrst, 'reload schema'"

# 5) PostgREST
(
	export PGRST_DB_URI="postgres://authenticator:$POSTGRES_PASSWORD@$DB_ADDR"
	export PGRST_DB_SCHEMAS=public,storage,graphql_public PGRST_DB_ANON_ROLE=anon
	export PGRST_DB_EXTRA_SEARCH_PATH=public,extensions PGRST_DB_MAX_ROWS=1000
	export PGRST_JWT_SECRET="$JWT_JWKS"
	export PGRST_APP_SETTINGS_JWT_SECRET="$JWT_SECRET" PGRST_APP_SETTINGS_JWT_EXP="$JWT_EXP"
	export PGRST_SERVER_HOST=127.0.0.1 PGRST_SERVER_PORT=3000
	exec gosu postgres postgrest
) &
pids+=($!)

# 6) 게이트웨이
XDG_DATA_HOME=/tmp/caddy XDG_CONFIG_HOME=/tmp/caddy \
	gosu postgres caddy run --config /opt/mywiki-db/Caddyfile --adapter caddyfile &
pids+=($!)

echo "mywiki-db: 준비 완료 (:8000 /rest/v1 /auth/v1 /storage/v1)"
# 어느 하나라도 죽으면 전부 내리고 비정상 종료 — compose의 restart 정책이 다시 띄운다.
set +e
wait -n "${pids[@]}"
echo "mywiki-db: 프로세스 하나가 종료돼 컨테이너를 내린다" >&2
stop 1
