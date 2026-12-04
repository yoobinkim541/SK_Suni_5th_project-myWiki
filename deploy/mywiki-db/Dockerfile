# syntax=docker/dockerfile:1
# mywiki-db — Supabase 호환 단일 컨테이너. 빌드 컨텍스트는 레포 루트다(docker-compose.yml의 db 서비스).
# 버전은 supabase/supabase docker/docker-compose.yml(2026-12 기준)을 따른다.
# PostgREST만 정적 바이너리 릴리스를 받는다(공식 이미지는 glibc라 Alpine 기반인 이 이미지에서 못 돈다).
FROM supabase/gotrue:v2.199.0 AS auth
FROM supabase/storage-api:v1.98.7 AS storage
FROM caddy:2-alpine AS caddy

FROM supabase/postgres:17.6.1.136
ARG TARGETARCH
ARG POSTGREST_VERSION=v16.6
RUN apk add --no-cache libstdc++ libgcc xz \
	&& case "$TARGETARCH" in arm64) arch=aarch64 ;; amd64) arch=x86-64 ;; *) echo "unsupported arch $TARGETARCH" >&2; exit 1 ;; esac \
	&& curl -fsSL "https://github.com/PostgREST/postgrest/releases/download/${POSTGREST_VERSION}/postgrest-${POSTGREST_VERSION}-linux-static-${arch}.tar.xz" \
	| xz -dc | tar -x -C /usr/local/bin postgrest \
	&& apk del xz

COPY --from=auth /usr/local/bin/auth /usr/local/bin/gotrue
COPY --from=auth /usr/local/etc/auth/migrations /usr/local/etc/auth/migrations
COPY --from=storage /usr/local/bin/node /usr/local/bin/node
COPY --from=storage /app /app
COPY --from=caddy /usr/bin/caddy /usr/local/bin/caddy

COPY deploy/mywiki-db/init/99-mywiki-roles.sql /docker-entrypoint-initdb.d/init-scripts/
COPY deploy/mywiki-db/gen-secrets.js deploy/mywiki-db/Caddyfile deploy/mywiki-db/schema-in-base.txt /opt/mywiki-db/
COPY --chmod=755 deploy/mywiki-db/entrypoint.sh /usr/local/bin/mywiki-db
# 빈 DB에 적용할 myWiki 스키마 — 파일 이름 순서대로 돈다.
COPY docs/architecture/myWiki_v2_supabase.sql /opt/mywiki-db/schema/0000-base.sql
COPY supabase/migrations/ /opt/mywiki-db/schema/
COPY database/seeds/seed.sql /opt/mywiki-db/schema/9999-seed.sql

EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=5s --start-period=180s --retries=3 CMD ["mywiki-db", "health"]
ENTRYPOINT ["mywiki-db"]
CMD ["run"]
