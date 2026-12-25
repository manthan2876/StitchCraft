import React, { useState, useEffect } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { useLanguage } from '../context/LanguageContext';
import { useTheme } from '../context/ThemeContext';
import { GiScissors, GiPadlock } from 'react-icons/gi';
import { MdEmail, MdVisibility, MdVisibilityOff } from 'react-icons/md';
import { validateEmail, validateRequired } from '../utils/formValidators';

export const Login = () => {
  const { t, language, changeLanguage } = useLanguage();
  const { themePreference, setTheme } = useTheme();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');
  const [fieldErrors, setFieldErrors] = useState({});
  const { login, loading, user } = useAuth();
  const navigate = useNavigate();

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  useEffect(() => {
    if (user) {
      navigate(user.shopId ? '/dashboard' : '/onboarding', { replace: true });
    }
  }, [user, navigate]);

  const handleSubmit = async (e) => {
    e.preventDefault();
    const errs = {};
    const emailErr = validateEmail(email, true);
    if (emailErr) errs.email = emailErr;
    const passErr = validateRequired(password, tf('password', 'Password'));
    if (passErr) errs.password = passErr;

    if (Object.keys(errs).length > 0) {
      setFieldErrors(errs);
      setErrorMsg(tf('fixFormErrors', 'Please correct the errors below.'));
      return;
    }

    try {
      const profile = await login(email, password);
      navigate(profile?.shopId ? '/dashboard' : '/onboarding', { replace: true });
    } catch (err) {
      setErrorMsg(err.message);
    }
  };

  return (
    <div className="min-h-screen w-full bg-bg-primary flex flex-col items-center justify-center p-4 relative">
      <div className="absolute top-4 right-4 flex items-center gap-2">
        <select
          aria-label="Language"
          value={language}
          onChange={(e) => changeLanguage(e.target.value)}
          className="bg-bg-secondary border border-border-subtle rounded-lg px-2.5 py-1.5 text-xs font-semibold text-text-main outline-none"
        >
          <option value="gu">ગુજરાતી</option>
          <option value="en">English</option>
          <option value="hi">हिन्दी</option>
        </select>
        <select
          aria-label="Theme"
          value={themePreference}
          onChange={(e) => setTheme(e.target.value)}
          className="bg-bg-secondary border border-border-subtle rounded-lg px-2.5 py-1.5 text-xs font-semibold text-text-main outline-none"
        >
          <option value="system">{tf('systemTheme', 'System')}</option>
          <option value="light">{tf('lightTheme', 'Light')}</option>
          <option value="dark">{tf('darkTheme', 'Dark')}</option>
        </select>
      </div>

      <div className="w-full max-w-[400px] bg-bg-secondary rounded-xl border border-border-subtle p-8">
        <form onSubmit={handleSubmit} className="w-full flex flex-col items-center">
          <div className="flex flex-col items-center gap-2 mb-7">
            <div className="w-12 h-12 rounded-xl bg-color-accent-purple flex items-center justify-center text-white">
              <GiScissors className="w-6 h-6 transform -rotate-45" />
            </div>
            <h1 className="text-xl font-bold text-text-main mt-1 tracking-wide">StitchCraft</h1>
            <p className="text-xs text-text-muted font-medium">{tf('masterjiShopPortal', 'Tailor Studio')}</p>
          </div>

          <div className="flex flex-col gap-4 w-full">
            <div className="flex flex-col gap-1.5 text-left">
              <label htmlFor="login-email" className="text-xs font-semibold text-text-muted">{tf('emailAddress', 'Email Address')}</label>
              <div className="relative">
                <MdEmail className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-5 h-5 pointer-events-none" />
                <input
                  id="login-email"
                  type="email"
                  value={email}
                  onChange={(e) => { setEmail(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, email: '' })); }}
                  placeholder="name@shop.com"
                  aria-invalid={fieldErrors.email ? 'true' : undefined}
                  aria-describedby={fieldErrors.email ? 'login-email-error' : undefined}
                  className={`w-full pl-11 pr-4 py-3 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm transition-colors
                    ${fieldErrors.email ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
              </div>
              {fieldErrors.email && <span id="login-email-error" role="alert" className="text-xs text-color-accent-pink font-medium">{fieldErrors.email}</span>}
            </div>

            <div className="flex flex-col gap-1.5 text-left">
              <div className="flex items-center justify-between">
                <label htmlFor="login-password" className="text-xs font-semibold text-text-muted">{tf('password', 'Password')}</label>
                <Link
                  to="/forgot-password"
                  className="text-xs font-semibold text-color-accent-purple hover:underline"
                >
                  {tf('forgotPassword', 'Forgot password?')}
                </Link>
              </div>
              <div className="relative">
                <GiPadlock className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-5 h-5 pointer-events-none" />
                <input
                  id="login-password"
                  type={showPassword ? 'text' : 'password'}
                  value={password}
                  onChange={(e) => { setPassword(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, password: '' })); }}
                  placeholder="••••••••"
                  aria-invalid={fieldErrors.password ? 'true' : undefined}
                  aria-describedby={fieldErrors.password ? 'login-password-error' : undefined}
                  className={`w-full pl-11 pr-11 py-3 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm transition-colors
                    ${fieldErrors.password ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(prev => !prev)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-text-muted hover:text-text-main p-1 cursor-pointer"
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                >
                  {showPassword ? <MdVisibilityOff className="w-5 h-5" /> : <MdVisibility className="w-5 h-5" />}
                </button>
              </div>
              {fieldErrors.password && <span id="login-password-error" role="alert" className="text-xs text-color-accent-pink font-medium">{fieldErrors.password}</span>}
            </div>

            {errorMsg && (
              <p role="alert" className="text-xs text-color-accent-pink font-semibold text-center mt-1">
                {errorMsg}
              </p>
            )}

            <button
              type="submit"
              disabled={loading}
              className="mt-2 w-full py-3 bg-color-accent-purple hover:bg-color-accent-purple-hover text-text-inverse font-semibold rounded-lg transition-colors cursor-pointer disabled:opacity-50 text-sm"
            >
              {loading ? tf('loggingIn', 'Signing in...') : tf('signIn', 'Sign in')}
            </button>
          </div>

          <div className="mt-6 text-center">
            <span className="text-xs text-text-muted font-medium">
              {tf('dontHaveAccount', "Don't have an account?")}{' '}
              <Link to="/signup" className="text-color-accent-purple font-semibold hover:underline">
                {tf('signUp', 'Sign up')}
              </Link>
            </span>
          </div>
        </form>
      </div>
    </div>
  );
};

export default Login;
