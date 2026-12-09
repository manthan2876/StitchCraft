/* middleware/errorMiddleware.js */

export const errorHandler = (err, req, res, next) => {
  const statusCode = err?.statusCode || err?.status || 500;
  const isProd = process.env.NODE_ENV === 'production';

  console.error('Unhandled error:', isProd ? (err?.message || 'Unknown error') : (err?.stack || err));

  const message = isProd && statusCode >= 500
    ? 'Internal Server Error'
    : (err?.message || 'Internal Server Error');

  const body = { message };
  if (!isProd && err?.stack) {
    body.stack = err.stack;
  }

  res.status(statusCode).json(body);
};

export default errorHandler;
