import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { supabase, supabaseAuthAdmin, createAuthClient } from '../config/supabase.js';
import { validateRuntimeEnv, isServiceRoleKey, isTestRuntime } from '../config/env.js';
import { errorHandler } from '../middleware/errorMiddleware.js';
import { createHealthHandler } from '../routes/index.js';
import { deleteMediaFile } from '../controllers/uploadController.js';

const createMockRes = () => {
  let statusCode = 200;
  let body = null;
  return {
    status(code) {
      statusCode = code;
      return this;
    },
    json(payload) {
      body = payload;
      return this;
    },
    getStatusCode: () => statusCode,
    getBody: () => body,
  };
};

const makeJwtWithRole = (role) => {
  const header = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');
  const payload = Buffer.from(JSON.stringify({ role })).toString('base64url');
  return `${header}.${payload}.sig`;
};

describe('Task 1 & Task 3: Production Deployment & Health Hardening', () => {
  describe('validateRuntimeEnv', () => {
    it('recognizes only Node test-runner context as test mode', () => {
      assert.ok(process.env.NODE_TEST_CONTEXT);
      assert.equal(isTestRuntime(process.env), true);
      assert.equal(isTestRuntime({ NODE_ENV: 'test' }), false);
      assert.equal(isTestRuntime({ NODE_ENV: 'development' }), false);
      assert.equal(isTestRuntime({ NODE_ENV: 'production', NODE_TEST_CONTEXT: 'child-v8' }), false);
    });

    it('rejects an anon key when argv contains a test-like path', () => {
      const supabaseConfigUrl = new URL('../config/supabase.js', import.meta.url).href;
      const script = `process.argv.push('/projects/stitchcraft-test/server.js'); await import(${JSON.stringify(supabaseConfigUrl)});`;
      const result = spawnSync(process.execPath, ['--input-type=module', '--eval', script], {
        encoding: 'utf8',
        env: {
          PATH: process.env.PATH,
          NODE_ENV: 'development',
          SUPABASE_URL: 'https://example.supabase.co',
          SUPABASE_SERVICE_ROLE_KEY: makeJwtWithRole('anon'),
        },
      });

      assert.notEqual(result.status, 0);
      assert.match(result.stderr, /service-role\/secret key/i);
    });

    it('does not treat NODE_ENV=test alone as a test-runner context', () => {
      assert.throws(
        () => validateRuntimeEnv({
          NODE_ENV: 'test',
          SUPABASE_URL: 'https://example.supabase.co',
          SUPABASE_SERVICE_ROLE_KEY: makeJwtWithRole('anon'),
        }),
        /service-role\/secret key/i,
      );
    });

    it('accepts valid production environment configuration', () => {
      const result = validateRuntimeEnv({
        NODE_ENV: 'production',
        PORT: '5000',
        SUPABASE_URL: 'https://example.supabase.co',
        SUPABASE_SERVICE_ROLE_KEY: makeJwtWithRole('service_role'),
        CLIENT_URL: 'https://stitchcraft-swart.vercel.app',
        UPLOAD_BUCKETS: 'profile-images,maap-images',
      });
      assert.equal(result.port, 5000);
      assert.deepEqual(result.uploadBuckets, ['profile-images', 'maap-images']);
    });

    it('rejects anon key and missing CLIENT_URL in production', () => {
      assert.throws(
        () => validateRuntimeEnv({
          NODE_ENV: 'production',
          SUPABASE_URL: 'https://example.supabase.co',
          SUPABASE_SERVICE_ROLE_KEY: makeJwtWithRole('anon'),
          CLIENT_URL: 'https://stitchcraft-swart.vercel.app',
        }),
        /service-role/i,
      );

      assert.throws(
        () => validateRuntimeEnv({
          NODE_ENV: 'production',
          SUPABASE_URL: 'https://example.supabase.co',
          SUPABASE_SERVICE_ROLE_KEY: 'sb_secret_test_key',
        }),
        /CLIENT_URL/i,
      );
    });

    it('rejects malformed FIREBASE_SERVICE_ACCOUNT JSON and invalid PORT', () => {
      assert.throws(
        () => validateRuntimeEnv({
          NODE_ENV: 'production',
          PORT: 'not-a-port',
          SUPABASE_URL: 'https://example.supabase.co',
          SUPABASE_SERVICE_ROLE_KEY: 'sb_secret_test_key',
          CLIENT_URL: 'https://stitchcraft-swart.vercel.app',
        }),
        /PORT/i,
      );

      assert.throws(
        () => validateRuntimeEnv({
          NODE_ENV: 'production',
          SUPABASE_URL: 'https://example.supabase.co',
          SUPABASE_SERVICE_ROLE_KEY: 'sb_secret_test_key',
          CLIENT_URL: 'https://stitchcraft-swart.vercel.app',
          FIREBASE_SERVICE_ACCOUNT: '{invalid-json',
        }),
        /FIREBASE_SERVICE_ACCOUNT/i,
      );
    });

    it('identifies service_role JWTs and sb_secret_ keys accurately', () => {
      assert.equal(isServiceRoleKey('sb_secret_abc'), true);
      assert.equal(isServiceRoleKey(makeJwtWithRole('service_role')), true);
      assert.equal(isServiceRoleKey(makeJwtWithRole('anon')), false);
      assert.equal(isServiceRoleKey('sb_publishable_abc'), false);
    });
  });

  describe('errorHandler production behavior', () => {
    it('omits stack and masks 500 internal error messages in production', () => {
      const prevEnv = process.env.NODE_ENV;
      process.env.NODE_ENV = 'production';
      try {
        const res = createMockRes();
        const err = new Error('Supabase SQL syntax error on secret_table');
        errorHandler(err, {}, res, () => {});
        assert.equal(res.getStatusCode(), 500);
        assert.deepEqual(res.getBody(), { message: 'Internal Server Error' });
        assert.equal('stack' in res.getBody(), false);
      } finally {
        process.env.NODE_ENV = prevEnv;
      }
    });

    it('preserves statusCode on explicit 4xx errors such as CORS 403', () => {
      const prevEnv = process.env.NODE_ENV;
      process.env.NODE_ENV = 'production';
      try {
        const res = createMockRes();
        const err = new Error('Not allowed by CORS');
        err.statusCode = 403;
        errorHandler(err, {}, res, () => {});
        assert.equal(res.getStatusCode(), 403);
        assert.deepEqual(res.getBody(), { message: 'Not allowed by CORS' });
      } finally {
        process.env.NODE_ENV = prevEnv;
      }
    });
  });

  describe('createHealthHandler', () => {
    it('returns 200 ok with timestamp when app_records query succeeds', async () => {
      const mockClient = {
        from(table) {
          assert.equal(table, 'app_records');
          return {
            select(cols) {
              assert.equal(cols, 'source_id');
              return {
                limit(n) {
                  assert.equal(n, 1);
                  return Promise.resolve({ data: [], error: null });
                },
              };
            },
          };
        },
      };

      const res = createMockRes();
      await createHealthHandler(mockClient)({}, res);
      assert.equal(res.getStatusCode(), 200);
      assert.equal(res.getBody().status, 'ok');
      assert.ok(typeof res.getBody().timestamp === 'string');
    });

    it('returns 503 degraded without leaking error details on Supabase error', async () => {
      const mockClient = {
        from() {
          return {
            select() {
              return {
                limit() {
                  return Promise.resolve({ data: null, error: { message: 'connection refused' } });
                },
              };
            },
          };
        },
      };

      const res = createMockRes();
      await createHealthHandler(mockClient)({}, res);
      assert.equal(res.getStatusCode(), 503);
      assert.equal(res.getBody().status, 'degraded');
      assert.equal('error' in res.getBody(), false);
    });
  });

  describe('uploadController deleteMediaFile bucket guard', () => {
    it('rejects unauthorized buckets before attempting storage delete', async () => {
      const req = {
        user: { shopId: 'shop-1', role: 'owner' },
        body: { bucket: 'private-other-bucket', path: 'shop-1/file.jpg' },
      };
      const res = createMockRes();
      await deleteMediaFile(req, res);
      assert.equal(res.getStatusCode(), 400);
      assert.match(res.getBody().message, /invalid or unauthorized bucket/i);
    });
  });

  describe('Service-role client isolation from user auth sessions', () => {
    it('keeps DB client locked to service-role accessToken and separates ephemeral auth clients', () => {
      assert.equal(typeof supabase.accessToken, 'function');
      assert.throws(() => supabase.auth.signInWithPassword, /accessToken/i);
      assert.equal(typeof supabaseAuthAdmin.auth.getUser, 'function');
      const ephemeralA = createAuthClient();
      const ephemeralB = createAuthClient();
      assert.notEqual(ephemeralA, ephemeralB);
      assert.notEqual(ephemeralA, supabase);
    });
  });
});
