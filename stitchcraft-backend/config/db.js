import { validateRuntimeEnv } from './env.js';

const connectDB = async () => {
  const config = validateRuntimeEnv(process.env);
  console.log('Supabase database configured');
  return config;
};

export default connectDB;
