import { supabase as supabaseAdmin } from '../../config/supabase.js';
import { sendJsonError } from '../../config/apiError.js';

export const updatePassword = async (req, res) => {
  const body = req.body || {};
  const newPassword = String(body.newPassword || body.password || '');
  if (newPassword.length < 8) {
    return sendJsonError(res, 400, 'WEAK_PASSWORD', 'Password must be at least 8 characters long', { requestId: req.requestId });
  }

  const { error } = await supabaseAdmin.auth.admin.updateUserById(req.user.supabaseId, {
    password: newPassword,
  });
  if (error) {
    return sendJsonError(res, 400, 'PASSWORD_UPDATE_FAILED', error.message, { requestId: req.requestId });
  }

  return res.json({ data: { updated: true }, requestId: req.requestId });
};

export const resendVerification = async (req, res) => {
  const email = String(req.body?.email || req.user?.email || '').trim().toLowerCase();
  if (!email) {
    return sendJsonError(res, 400, 'EMAIL_REQUIRED', 'email is required', { requestId: req.requestId });
  }

  const { error } = await supabaseAdmin.auth.resend({
    type: 'signup',
    email,
  });
  if (error) {
    return sendJsonError(res, 400, 'RESEND_FAILED', error.message, { requestId: req.requestId });
  }

  return res.json({ data: { sent: true, email }, requestId: req.requestId });
};

export default { updatePassword, resendVerification };
