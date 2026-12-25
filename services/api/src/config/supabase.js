import { createClient } from '@supabase/supabase-js';
import dotenv from 'dotenv';
import { isServiceRoleKey, isTestRuntime } from './env.js';

dotenv.config();

const isTest = isTestRuntime();

const supabaseUrl = process.env.SUPABASE_URL || (isTest ? 'https://placeholder.supabase.co' : null);
const supabaseKey = process.env.SUPABASE_SERVICE_ROLE_KEY || (isTest ? 'placeholder-key-for-test-suite' : null);
const supabaseAnonKey =
  process.env.SUPABASE_PUBLISHABLE_KEY ||
  process.env.SUPABASE_ANON_KEY ||
  (isTest ? 'placeholder-publishable-key-for-test-suite' : null);

if (!supabaseUrl || !supabaseKey) {
  throw new Error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required');
}

if (!isTest && !isServiceRoleKey(supabaseKey)) {
  throw new Error(
    'SUPABASE_SERVICE_ROLE_KEY must be a Supabase service-role/secret key; anon or publishable keys cannot write stitchcraft_v2',
  );
}

const serverAuthOptions = {
  autoRefreshToken: false,
  persistSession: false,
  detectSessionInUrl: false,
};

const dbSchema = process.env.SUPABASE_DB_SCHEMA || 'stitchcraft_v2';

// Dedicated service-role DB/Storage client: accessToken prevents any user session
// from ever overriding the server Authorization header and hitting RLS failures.
export const supabase = createClient(
  supabaseUrl,
  supabaseKey,
  {
    db: { schema: dbSchema },
    auth: serverAuthOptions,
    accessToken: async () => (supabaseKey.startsWith('sb_secret_') ? null : supabaseKey),
  },
);

// Stateless Auth Admin client for getUser(), admin.updateUserById(), resend(), resetPasswordForEmail().
export const supabaseAuthAdmin = createClient(
  supabaseUrl,
  supabaseKey,
  { auth: serverAuthOptions },
);

// Fresh per-request Auth client for signInWithPassword(), signUp(), and verifyOtp()
// so end-user sessions are never shared across requests or persisted in memory.
export const createAuthClient = () => createClient(
  supabaseUrl,
  supabaseKey,
  { auth: serverAuthOptions },
);

// Per-user Supabase client carrying the caller's access token. Express verifies the
// JWT and this client enforces RLS as the signed-in user; the secret key is not used
// for tenant reads or writes.
export const createPerUserClient = (accessToken) => {
  if (!supabaseUrl || !supabaseAnonKey) {
    throw new Error('SUPABASE_PUBLISHABLE_KEY is required for per-user Supabase clients');
  }
  return createClient(supabaseUrl, supabaseAnonKey, {
    db: { schema: dbSchema },
    auth: serverAuthOptions,
    accessToken: async () => accessToken,
  });
};
