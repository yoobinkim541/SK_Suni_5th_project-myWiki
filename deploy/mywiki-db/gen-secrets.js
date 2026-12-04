// 첫 기동 때 한 번만 실행돼 DB 비밀번호와 JWT 키 묶음을 만든다 (entrypoint.sh가 볼륨에 저장).
// Supabase self-hosting의 docker/utils/generate-keys.sh·add-new-auth-keys.sh와 같은 형식이다.
//   - JWT_SECRET            : HS256 공유 비밀 — ANON_KEY·SERVICE_ROLE_KEY 서명과 검증
//   - JWT_KEYS / JWT_JWKS   : ES256 키쌍 — Auth가 로그인 토큰을 서명하고, 백엔드는
//                             /auth/v1/.well-known/jwks.json으로 검증한다 (src/api/auth.py)
// 출력은 bash에서 source 할 수 있는 KEY='value' 줄이다(JSON 값에 작은따옴표는 없다).
const crypto = require("crypto");

const b64url = (v) => Buffer.from(v).toString("base64url");
const jwtSecret = crypto.randomBytes(32).toString("base64url");
const postgresPassword = crypto.randomBytes(24).toString("hex");

const { privateKey } = crypto.generateKeyPairSync("ec", { namedCurve: "P-256" });
const jwk = privateKey.export({ format: "jwk" });
const kid = crypto.randomUUID();
const oct = { kty: "oct", k: b64url(jwtSecret), alg: "HS256" };
const ec = { kty: "EC", kid, use: "sig", alg: "ES256", ext: true, crv: jwk.crv, x: jwk.x, y: jwk.y };

function signHS256(payload) {
  const data = `${b64url(JSON.stringify({ alg: "HS256", typ: "JWT" }))}.${b64url(JSON.stringify(payload))}`;
  return `${data}.${crypto.createHmac("sha256", jwtSecret).update(data).digest("base64url")}`;
}

const iat = Math.floor(Date.now() / 1000);
const exp = iat + 10 * 365 * 24 * 3600;
const out = {
  POSTGRES_PASSWORD: postgresPassword,
  JWT_SECRET: jwtSecret,
  ANON_KEY: signHS256({ role: "anon", iss: "supabase", iat, exp }),
  SERVICE_ROLE_KEY: signHS256({ role: "service_role", iss: "supabase", iat, exp }),
  JWT_KEYS: JSON.stringify([{ ...ec, key_ops: ["sign", "verify"], d: jwk.d }, oct]),
  JWT_JWKS: JSON.stringify({ keys: [{ ...ec, key_ops: ["verify"] }, oct] }),
};
for (const [k, v] of Object.entries(out)) console.log(`${k}='${v}'`);
