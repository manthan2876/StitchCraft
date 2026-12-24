import express from 'express';
import helmet from 'helmet';
import dotenv from 'dotenv';
import { pathToFileURL } from 'node:url';
import connectDB from './config/db.js';
import corsMiddleware from './config/cors.js';
import apiRouter from './routes/index.js';
import v1Router from './routes/v1.js';
import errorHandler from './middleware/errorMiddleware.js';
import { apiLimiter } from './middleware/securityMiddleware.js';

// Load environment variables
dotenv.config();
const app = express();

// Render terminates the public proxy and forwards X-Forwarded-For.
app.set('trust proxy', 1);

// Middleware
app.use(helmet({
  crossOriginResourcePolicy: { policy: 'cross-origin' },
}));
app.use(corsMiddleware);

const defaultJsonParser = express.json({ limit: '256kb' });
const importJsonParser = express.json({ limit: '2mb' });
app.use((req, res, next) => (
  req.path.startsWith('/api/auth/account/')
    ? importJsonParser(req, res, next)
    : defaultJsonParser(req, res, next)
));

app.use('/api', apiLimiter);

// API Routes
app.use('/api', apiRouter);

// Versioned API alongside /api until clients have migrated (Phase 10, cutover).
app.use('/v1', apiLimiter);
app.use('/v1', v1Router);

// Error handling middleware
app.use(errorHandler);

const PORT = process.env.PORT || 5000;

export const startServer = async () => {
  const config = await connectDB();
  const listenPort = config?.port || PORT;
  const server = app.listen(listenPort, '0.0.0.0', () => {
    console.log(`Server running in ${process.env.NODE_ENV || 'development'} mode on port ${listenPort}`);
  });

  const shutdown = (signal) => {
    console.log(`Received ${signal}, shutting down gracefully...`);
    server.close(() => {
      process.exit(0);
    });
    setTimeout(() => {
      process.exit(1);
    }, 10000).unref();
  };

  process.once('SIGTERM', () => shutdown('SIGTERM'));
  process.once('SIGINT', () => shutdown('SIGINT'));

  return server;
};

const isMainModule = process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href;
if (isMainModule) {
  startServer().catch((error) => {
    console.error(`Server startup failed: ${error.message}`);
    process.exitCode = 1;
  });
}

export default app;
