const isPlaceholderTestEnv = (env) => {
  if (env.NODE_ENV === 'production') return false;
  return (
    env.NODE_ENV === 'test' ||
    env.npm_lifecycle_event === 'test' ||
    process.argv.some((arg) => arg.includes('test'))
  );
};

export const isServiceRoleKey = (key) => {
  if (typeof key !== 'string' || !key.trim()) return false;
  if (key.startsWith('sb_secret_')) return true;
  if (!key.startsWith('eyJ')) return false;

  try {
    const payload = JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString('utf8'));
    return payload.role === 'service_role';
  } catch {
    return false;
  }
};

export const validateRuntimeEnv = (env = process.env) => {
  const isTest = isPlaceholderTestEnv(env);
  if (isTest) {
    return {
      port: Number(env.PORT) || 5000,
      uploadBuckets: (env.UPLOAD_BUCKETS || 'profile-images,maap-images')
        .split(',')
        .map((b) => b.trim())
        .filter(Boolean),
    };
  }

  const supabaseUrl = env.SUPABASE_URL?.trim();
  const supabaseKey = env.SUPABASE_SERVICE_ROLE_KEY?.trim();

  if (!supabaseUrl || !supabaseKey) {
    throw new Error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required');
  }

  let parsedSupabaseUrl;
  try {
    parsedSupabaseUrl = new URL(supabaseUrl);
  } catch {
    throw new Error('SUPABASE_URL must be a valid absolute URL');
  }

  if (env.NODE_ENV === 'production' && parsedSupabaseUrl.protocol !== 'https:') {
    throw new Error('SUPABASE_URL must use https:// when NODE_ENV=production');
  }

  if (!isServiceRoleKey(supabaseKey)) {
    throw new Error(
      'SUPABASE_SERVICE_ROLE_KEY must be a Supabase service-role/secret key; anon or publishable keys cannot write app_records',
    );
  }

  if (env.NODE_ENV === 'production' && !env.CLIENT_URL?.trim() && !env.ALLOWED_ORIGINS?.trim()) {
    throw new Error('CLIENT_URL (or ALLOWED_ORIGINS) is required when NODE_ENV=production');
  }

  const rawPort = env.PORT ?? '5000';
  const port = Number(rawPort);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error('PORT must be an integer between 1 and 65535');
  }

  const uploadBuckets = (env.UPLOAD_BUCKETS || 'profile-images,maap-images')
    .split(',')
    .map((b) => b.trim())
    .filter(Boolean);
  if (uploadBuckets.length === 0) {
    throw new Error('UPLOAD_BUCKETS must contain at least one bucket name');
  }

  const firebaseRaw = env.FIREBASE_SERVICE_ACCOUNT?.trim();
  if (firebaseRaw && firebaseRaw.startsWith('{')) {
    try {
      const parsed = JSON.parse(firebaseRaw);
      if (!parsed || typeof parsed !== 'object' || !parsed.project_id) {
        throw new Error('missing project_id');
      }
    } catch (err) {
      throw new Error(`FIREBASE_SERVICE_ACCOUNT is not valid service-account JSON: ${err.message}`);
    }
  }

  return { port, uploadBuckets };
};

export default validateRuntimeEnv;
