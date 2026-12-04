// [LIVE] Supabase Auth 자체는 바로 연결 가능 — src/api/auth.py가 이 세션의 JWT를 검증한다.
// LoginScreen.jsx의 handleLogin 주석("실제 연동 시: supabase.auth.signInWithOAuth")을 그대로 구현.
import { apiFetch } from './client';
import { supabase } from './supabaseClient';

/**
 * provider: 'google' | 'github' | 'custom:naver'
 *   — EntryFlow.jsx · ProfilePanel.jsx의 OAUTH_PROVIDERS.key와 맞춤.
 *     'custom:naver'는 Supabase Custom Providers(OIDC)에 등록한 Provider Identifier다.
 *
 * redirectTo를 도메인 하드코딩 대신 window.location.origin으로 두면 로컬(5173)과 배포
 * 양쪽에서 그대로 동작한다. 콜백은 토큰을 URL 해시로 실어 오고 supabaseClient.js의
 * detectSessionInUrl이 이를 세션으로 바꾸므로, 전용 콜백 라우트 없이 루트로 돌려보내면 된다.
 * (단 Supabase Authentication → URL Configuration → Redirect URLs 에 해당 origin이 등록돼 있어야 한다)
 */
const USE_MOCK = import.meta.env.VITE_USE_MOCK !== 'false';

export function signInWithProvider(provider) {
  // 목업 모드에는 로그인 서버가 없다 — OAuth로 보내면 접속 불가 페이지로 빠지므로 여기서 막는다.
  if (USE_MOCK) {
    window.alert('지금은 데모(목업) 모드라 로그인이 꺼져 있습니다. 건너뛰기로 둘러봐 주세요.');
    return Promise.resolve();
  }
  return supabase.auth.signInWithOAuth({
    provider,
    options: { redirectTo: `${window.location.origin}/` },
  });
}

export function signOut() {
  return supabase.auth.signOut();
}

// [LIVE] src/api/main.py의 DELETE /account 실제 연결.
// 본인 계정만 지울 수 있다(user_id를 넘기지 않음 — 서버가 토큰의 sub로 판단).
// 성공해도 서버는 profiles를 하드 삭제하지 않고 deleted_at만 남긴다(팀 공유 대화 등
// 다른 사람이 보는 콘텐츠가 함께 사라지지 않게 하기 위함) — 호출부(App.jsx)가 이어서
// signOut()까지 해야 브라우저 세션도 정리된다.
export function deleteAccount() {
  return apiFetch('/account', { method: 'DELETE' });
}

export async function getCurrentSession() {
  const { data } = await supabase.auth.getSession();
  return data.session;
}

// [설계 필요] SurveyScreen.jsx는 지금 선호도(keyword/role/age)를 localStorage에만 저장한다.
// "계정에 저장됩니다"라는 화면 문구대로 서버에 남기려면 profiles 테이블에
// 저장할 컬럼이 없다(현재 profiles: id, display_name, department, created_at, updated_at).
// prefs jsonb 컬럼 추가 여부는 스키마 변경이라 팀 확인 후 진행 — 그 전까지는
// SurveyScreen의 localStorage 저장 방식을 그대로 두는 게 맞다(임의로 만들지 않음).

// OAuth 콜백 직후 세션인지(=방금 가입한 계정인지) 판단한다.
// EntryFlow 진입 시점에 선호조사(3단계)를 보여줄지, 곧장 대시보드로 보낼지 가르는 데 쓴다.
// 판단할 정보가 없으면 신규로 본다(최악의 경우 이미 온보딩한 사용자가 한 번 더 보는 정도라 안전).
const NEW_ACCOUNT_WINDOW_MS = 5 * 60 * 1000; // 5분

export function isNewAccount(session) {
  const createdAt = session?.user?.created_at;
  const lastSignInAt = session?.user?.last_sign_in_at;
  if (!createdAt || !lastSignInAt) return true;
  const diffMs = Math.abs(new Date(lastSignInAt).getTime() - new Date(createdAt).getTime());
  return diffMs <= NEW_ACCOUNT_WINDOW_MS;
}
