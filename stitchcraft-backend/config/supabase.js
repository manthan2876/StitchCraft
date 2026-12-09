import { createClient } from '@supabase/supabase-js';
import dotenv from 'dotenv';
import { isServiceRoleKey } from './env.js';

dotenv.config();

const isTest = process.env.NODE_ENV === 'test' ||
  process.env.npm_lifecycle_event === 'test' ||
  process.argv.some(arg => arg.includes('test'));

const supabaseUrl = process.env.SUPABASE_URL || (isTest ? 'https://placeholder.supabase.co' : null);
const supabaseKey = process.env.SUPABASE_SERVICE_ROLE_KEY || (isTest ? 'placeholder-key-for-test-suite' : null);

if (!supabaseUrl || !supabaseKey) {
  throw new Error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required');
}

if (!isTest && !isServiceRoleKey(supabaseKey)) {
  throw new Error(
    'SUPABASE_SERVICE_ROLE_KEY must be a Supabase service-role/secret key; anon or publishable keys cannot write app_records',
  );
}

const serverAuthOptions = {
  autoRefreshToken: false,
  persistSession: false,
  detectSessionInUrl: false,
};

// Dedicated service-role DB/Storage client: accessToken prevents any user session
// from ever overriding the server Authorization header and hitting RLS failures.
export const supabase = createClient(
  supabaseUrl,
  supabaseKey,
  {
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
