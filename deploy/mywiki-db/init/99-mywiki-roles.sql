-- 첫 initdb 때 supabase/postgres의 init-scripts 마지막에 실행된다 (supabase docker/volumes/db/roles.sql·jwt.sql과 같은 내용).
-- 각 서비스 접속 계정의 비밀번호를 entrypoint.sh가 만든 POSTGRES_PASSWORD로 맞춘다.
\set pgpass `echo "$POSTGRES_PASSWORD"`
\set jwt_exp `echo "$JWT_EXP"`

ALTER USER authenticator WITH PASSWORD :'pgpass';
ALTER USER pgbouncer WITH PASSWORD :'pgpass';
ALTER USER supabase_auth_admin WITH PASSWORD :'pgpass';
ALTER USER supabase_storage_admin WITH PASSWORD :'pgpass';
ALTER DATABASE postgres SET "app.settings.jwt_exp" TO :'jwt_exp';
