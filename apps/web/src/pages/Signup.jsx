import React, { useState, useEffect } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth';
import { useLanguage } from '../context/LanguageContext';
import { useTheme } from '../context/ThemeContext';
import supabase from '../services/supabase';
import { GiScissors, GiPadlock } from 'react-icons/gi';
import { MdEmail, MdPerson, MdStore, MdPhone, MdLocationOn, MdVisibility, MdVisibilityOff, MdCheckCircleOutline } from 'react-icons/md';
import { useLocalizedValidators } from '../hooks/useLocalizedValidators';
import Dropdown from '../components/common/Dropdown';

export const Signup = () => {
  const { t, language, changeLanguage } = useLanguage();
  const { validateEmail, validatePhone, validateMinLength, validatePassword, formatApiError } = useLocalizedValidators();
  const { themePreference, setTheme } = useTheme();
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [shopName, setShopName] = useState('');
  const [phone, setPhone] = useState('');
  const [address, setAddress] = useState('');
  const [errorMsg, setErrorMsg] = useState('');
  const [fieldErrors, setFieldErrors] = useState({});
  const [awaitingVerification, setAwaitingVerification] = useState(false);
  const [resendMsg, setResendMsg] = useState('');
  const [resending, setResending] = useState(false);
  const { register, loading, user } = useAuth();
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

  const validateForm = () => {
    const errs = {};
    const nameErr = validateMinLength(name, 2, tf('masterjiName', 'Name'));
    if (nameErr) errs.name = nameErr;

    const emailErr = validateEmail(email, true);
    if (emailErr) errs.email = emailErr;

    const passErr = validatePassword(password, 6);
    if (passErr) errs.password = passErr;

    const shopErr = validateMinLength(shopName, 2, tf('shopNameRequired', 'Shop name'));
    if (shopErr) errs.shopName = shopErr;

    if (phone && phone.trim()) {
      const phoneErr = validatePhone(phone, false);
      if (phoneErr) errs.phone = phoneErr;
    }

    setFieldErrors(errs);
    return Object.keys(errs).length === 0;
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (!validateForm()) {
      setErrorMsg(tf('valPleaseFixErrors', 'Please fix the highlighted fields.'));
      return;
    }

    try {
      await register(name, email, password, shopName, phone, address);
      navigate('/dashboard', { replace: true });
    } catch (err) {
      if (String(err.message || '').toLowerCase().includes('verify')) {
        setAwaitingVerification(true);
        setErrorMsg('');
        return;
      }
      setErrorMsg(formatApiError(err));
    }
  };

  const handleResendVerification = async () => {
    setResending(true);
    setResendMsg('');
    try {
      const { error } = await supabase.auth.resend({
        type: 'signup',
        email: email.trim(),
      });
      if (error) throw error;
      setResendMsg(tf('verificationResent', 'Verification email sent again.'));
    } catch (err) {
      setResendMsg(err.message || 'Failed to resend verification email.');
    } finally {
      setResending(false);
    }
  };

  return (
    <div className="min-h-screen w-full bg-bg-primary flex flex-col items-center justify-center p-6 relative">
      <div className="absolute top-4 right-4 flex items-center gap-2">
        <Dropdown
          ariaLabel="Language"
          size="sm"
          align="right"
          minMenuWidth={130}
          value={language}
          onChange={changeLanguage}
          triggerClassName="!bg-bg-secondary !border-border-subtle"
          options={[
            { value: 'gu', label: 'ગુજરાતી' },
            { value: 'en', label: 'English' },
            { value: 'hi', label: 'हिन्दी' },
          ]}
        />
        <Dropdown
          ariaLabel="Theme"
          size="sm"
          align="right"
          minMenuWidth={120}
          value={themePreference}
          onChange={setTheme}
          triggerClassName="!bg-bg-secondary !border-border-subtle"
          options={[
            { value: 'system', label: tf('systemTheme', 'System') },
            { value: 'light', label: tf('lightTheme', 'Light') },
            { value: 'dark', label: tf('darkTheme', 'Dark') },
          ]}
        />
      </div>

      <div className="w-full max-w-[460px] bg-bg-secondary rounded-xl border border-border-subtle p-8 my-8">
        <div className="flex flex-col items-center gap-2 mb-6">
          <div className="w-12 h-12 rounded-xl bg-color-accent-purple flex items-center justify-center text-white">
            <GiScissors className="w-6 h-6 transform -rotate-45" />
          </div>
          <h1 className="text-xl font-bold text-text-main mt-1 tracking-wide">StitchCraft</h1>
          <p className="text-xs text-text-muted font-medium">{tf('masterjiShopPortal', 'Tailor Studio')}</p>
        </div>

        {awaitingVerification ? (
          <div className="flex flex-col items-center text-center py-4 gap-4">
            <div className="w-14 h-14 rounded-full bg-color-accent-emerald/15 text-color-accent-emerald flex items-center justify-center">
              <MdCheckCircleOutline className="w-8 h-8" />
            </div>
            <h2 className="text-lg font-bold text-text-main">{tf('checkYourEmail', 'Check your email')}</h2>
            <p className="text-xs text-text-muted leading-relaxed">
              {tf('verifyEmailSentDesc', 'We sent a verification link to your email. Please verify your email and then sign in.')}
            </p>
            <button
              type="button"
              onClick={handleResendVerification}
              disabled={resending}
              className="w-full py-2.5 rounded-lg border border-border-medium bg-bg-primary text-text-main text-xs font-semibold cursor-pointer disabled:opacity-60"
            >
              {resending ? tf('sending', 'Sending...') : tf('resendVerification', 'Resend verification email')}
            </button>
            {resendMsg && <p className="text-xs text-color-accent-emerald font-medium">{resendMsg}</p>}
            <Link
              to="/login"
              className="w-full py-3 bg-color-accent-purple text-text-inverse font-semibold rounded-lg text-sm text-center"
            >
              {tf('backToSignIn', 'Back to sign in')}
            </Link>
          </div>
        ) : (
          <form onSubmit={handleSubmit} noValidate className="w-full flex flex-col gap-4 text-left">
            <div className="flex flex-col gap-1.5">
              <label htmlFor="signup-name" className="text-xs font-semibold text-text-muted">{tf('masterjiName', 'Masterji name')} *</label>
              <div className="relative">
                <MdPerson className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-4.5 h-4.5 pointer-events-none" />
                <input
                  id="signup-name"
                  type="text"
                  value={name}
                  onChange={(e) => { setName(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, name: '' })); }}
                  placeholder={tf('fullName', 'Full name')}
                  className={`w-full pl-11 pr-4 py-2.5 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm
                    ${fieldErrors.name ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
              </div>
              {fieldErrors.name && <span className="text-xs text-color-accent-pink font-medium">{fieldErrors.name}</span>}
            </div>

            <div className="flex flex-col gap-1.5">
              <label htmlFor="signup-email" className="text-xs font-semibold text-text-muted">{tf('emailAddress', 'Email address')} *</label>
              <div className="relative">
                <MdEmail className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-4.5 h-4.5 pointer-events-none" />
                <input
                  id="signup-email"
                  type="email"
                  value={email}
                  onChange={(e) => { setEmail(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, email: '' })); }}
                  placeholder="name@shop.com"
                  className={`w-full pl-11 pr-4 py-2.5 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm
                    ${fieldErrors.email ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
              </div>
              {fieldErrors.email && <span className="text-xs text-color-accent-pink font-medium">{fieldErrors.email}</span>}
            </div>

            <div className="flex flex-col gap-1.5">
              <label htmlFor="signup-password" className="text-xs font-semibold text-text-muted">{tf('password', 'Password')} *</label>
              <div className="relative">
                <GiPadlock className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-4.5 h-4.5 pointer-events-none" />
                <input
                  id="signup-password"
                  type={showPassword ? 'text' : 'password'}
                  value={password}
                  onChange={(e) => { setPassword(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, password: '' })); }}
                  placeholder={tf('minSixChars', 'Min 6 characters')}
                  className={`w-full pl-12 pr-12 py-2.5 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm
                    ${fieldErrors.password ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(prev => !prev)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-text-muted hover:text-text-main p-1 cursor-pointer"
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                >
                  {showPassword ? <MdVisibilityOff className="w-4.5 h-4.5" /> : <MdVisibility className="w-4.5 h-4.5" />}
                </button>
              </div>
              {fieldErrors.password && <span className="text-xs text-color-accent-pink font-medium">{fieldErrors.password}</span>}
            </div>

            <div className="flex flex-col gap-1.5">
              <label htmlFor="signup-shop" className="text-xs font-semibold text-text-muted">{tf('shopNameRequired', 'Shop name *')}</label>
              <div className="relative">
                <MdStore className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-4.5 h-4.5 pointer-events-none" />
                <input
                  id="signup-shop"
                  type="text"
                  value={shopName}
                  onChange={(e) => { setShopName(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, shopName: '' })); }}
                  placeholder={tf('shopName', 'Shop name')}
                  className={`w-full pl-11 pr-4 py-2.5 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm
                    ${fieldErrors.shopName ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
              </div>
              {fieldErrors.shopName && <span className="text-xs text-color-accent-pink font-medium">{fieldErrors.shopName}</span>}
            </div>

            <div className="flex flex-col gap-1.5">
              <label htmlFor="signup-phone" className="text-xs font-semibold text-text-muted">{tf('contactPhone', 'Contact phone')}</label>
              <div className="relative">
                <MdPhone className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-4.5 h-4.5 pointer-events-none" />
                <input
                  id="signup-phone"
                  type="tel"
                  value={phone}
                  onChange={(e) => { setPhone(e.target.value); setErrorMsg(''); setFieldErrors(prev => ({ ...prev, phone: '' })); }}
                  placeholder="9876543210"
                  className={`w-full pl-11 pr-4 py-2.5 bg-bg-input border rounded-lg text-text-main placeholder:text-text-muted/60 outline-none text-sm
                    ${fieldErrors.phone ? 'border-color-accent-pink' : 'border-border-subtle focus:border-color-accent-purple'}`}
                />
              </div>
              {fieldErrors.phone && <span className="text-xs text-color-accent-pink font-medium">{fieldErrors.phone}</span>}
            </div>

            <div className="flex flex-col gap-1.5">
              <label htmlFor="signup-address" className="text-xs font-semibold text-text-muted">{tf('shopAddress', 'Shop address (optional)')}</label>
              <div className="relative">
                <MdLocationOn className="absolute left-3.5 top-1/2 -translate-y-1/2 text-text-muted w-4.5 h-4.5 pointer-events-none" />
                <input
                  id="signup-address"
                  type="text"
                  value={address}
                  onChange={(e) => { setAddress(e.target.value); setErrorMsg(''); }}
                  placeholder={tf('address', 'Address')}
                  className="w-full pl-11 pr-4 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-text-main placeholder:text-text-muted/60 outline-none focus:border-color-accent-purple text-sm"
                />
              </div>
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
              {loading ? tf('creatingAccount', 'Creating account...') : tf('createAccount', 'Create account')}
            </button>

            <div className="mt-2 text-center">
              <span className="text-xs text-text-muted font-medium">
                {tf('alreadyHaveAccount', 'Already have an account?')}{' '}
                <Link to="/login" className="text-color-accent-purple font-semibold hover:underline">
                  {tf('signIn', 'Sign in')}
                </Link>
              </span>
            </div>
          </form>
        )}
      </div>
    </div>
  );
};

export default Signup;
