import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// 목업 운영 모드 — Supabase 프로젝트가 정지돼 실데이터·로그인이 없는 동안에는 Vercel 환경변수
// (VITE_USE_MOCK)와 관계없이 data/mock*.js로 빌드한다. 실서비스를 다시 켤 때 false로 바꾼다.
const FORCE_MOCK = true;

export default defineConfig({
  plugins: [react()],
  define: FORCE_MOCK ? { 'import.meta.env.VITE_USE_MOCK': JSON.stringify('true') } : {},
});
