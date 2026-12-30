/**
 * Lightweight structured JSON request logger for production observability.
 * Logs method, path, status, durationMs, requestId, and userId without bodies or secrets.
 */
export const requestLogger = (req, res, next) => {
  const start = Date.now();
  res.on('finish', () => {
    const entry = {
      level: res.statusCode >= 500 ? 'error' : res.statusCode >= 400 ? 'warn' : 'info',
      ts: new Date().toISOString(),
      requestId: req.requestId || null,
      method: req.method,
      path: req.originalUrl?.split('?')[0] || req.path,
      status: res.statusCode,
      durationMs: Date.now() - start,
      userId: req.user?.supabaseId || null,
    };
    if (process.env.NODE_ENV !== 'test') {
      console.log(JSON.stringify(entry));
    }
  });
  next();
};

export default requestLogger;
