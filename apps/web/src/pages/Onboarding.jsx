import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { GiScissors } from 'react-icons/gi';
import { api } from '../services/api';
import { unwrapData } from '../services/v1Adapters';
import { useAuth } from '../hooks/useAuth';
import { useLanguage } from '../context/LanguageContext';
import { useLocalizedValidators } from '../hooks/useLocalizedValidators';
import Dropdown from '../components/common/Dropdown';

export const Onboarding = () => {
  const navigate = useNavigate();
  const { updateUser, user } = useAuth();
  const { t, language, changeLanguage } = useLanguage();
  const { validateRequired, formatApiError } = useLocalizedValidators();
  const [shopName, setShopName] = useState(user?.shopName || '');
  const [phone, setPhone] = useState('');
  const [address, setAddress] = useState('');
  const [upiId, setUpiId] = useState('');
  const [dailyCapacity, setDailyCapacity] = useState(3);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    const shopErr = validateRequired(shopName, tf('fieldShopName', 'Shop name'));
    if (shopErr) {
      setError(shopErr);
      return;
    }

    setSaving(true);
    setError('');
    try {
      const res = await api.post('/me/bootstrap', {
        shopName: shopName.trim(),
        displayName: user?.name || shopName.trim(),
        language,
        phone: phone.trim() || null,
        address: address.trim() || null,
        upiId: upiId.trim() || null,
        dailyCapacity: Math.max(1, Number(dailyCapacity) || 3),
      });
      const data = unwrapData(res);
      updateUser({
        profile: data?.profile,
        shop: data?.shop,
        shopId: data?.shop?.id || null,
        shopName: data?.shop?.name || shopName.trim(),
        language: data?.profile?.language || language,
      });
      navigate('/dashboard', { replace: true });
    } catch (err) {
      setError(formatApiError(err));
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="min-h-screen w-full bg-bg-primary flex flex-col items-center justify-center p-4">
      <div className="w-full max-w-[440px] bg-bg-secondary rounded-xl border border-border-subtle p-8">
        <div className="flex flex-col items-center gap-2 mb-6">
          <div className="w-12 h-12 rounded-xl bg-color-accent-purple flex items-center justify-center text-white">
            <GiScissors className="w-6 h-6 transform -rotate-45" />
          </div>
          <h1 className="text-xl font-bold text-text-main mt-1">{tf('setupYourShop', 'Set up your shop')}</h1>
          <p className="text-xs text-text-muted text-center">
            {tf('setupYourShopDesc', 'Enter your shop details to start using StitchCraft.')}
          </p>
        </div>

        <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4 text-left">
          <div className="flex flex-col gap-1">
            <label className="text-xs font-semibold text-text-muted">{tf('shopName', 'Shop name')} *</label>
            <input
              type="text"
              required
              value={shopName}
              onChange={(e) => setShopName(e.target.value)}
              className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
            />
          </div>

          <div className="flex flex-col gap-1">
            <label className="text-xs font-semibold text-text-muted">{tf('contactPhone', 'Contact phone')}</label>
            <input
              type="tel"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
            />
          </div>

          <div className="flex flex-col gap-1">
            <label className="text-xs font-semibold text-text-muted">{tf('address', 'Address')}</label>
            <input
              type="text"
              value={address}
              onChange={(e) => setAddress(e.target.value)}
              className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
            />
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div className="flex flex-col gap-1">
              <label className="text-xs font-semibold text-text-muted">UPI ID</label>
              <input
                type="text"
                value={upiId}
                onChange={(e) => setUpiId(e.target.value)}
                placeholder="name@upi"
                className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
              />
            </div>
            <div className="flex flex-col gap-1">
              <label className="text-xs font-semibold text-text-muted">{tf('dailyCapacity', 'Daily capacity')}</label>
              <input
                type="number"
                min="1"
                value={dailyCapacity}
                onChange={(e) => setDailyCapacity(e.target.value)}
                className="w-full px-3.5 py-2.5 bg-bg-input border border-border-subtle rounded-lg text-sm text-text-main outline-none focus:border-color-accent-purple"
              />
            </div>
          </div>

          <div className="flex flex-col gap-1">
            <label className="text-xs font-semibold text-text-muted">{tf('languageLabel', 'Language')}</label>
            <Dropdown
              value={language}
              onChange={changeLanguage}
              ariaLabel={tf('languageLabel', 'Language')}
              options={[
                { value: 'gu', label: 'ગુજરાતી (Gujarati)' },
                { value: 'en', label: 'English' },
                { value: 'hi', label: 'हिन्दी (Hindi)' },
              ]}
            />
          </div>

          {error && <p role="alert" className="text-xs text-color-accent-pink font-semibold text-center">{error}</p>}

          <button
            type="submit"
            disabled={saving}
            className="mt-2 w-full py-3 bg-color-accent-purple text-text-inverse font-semibold rounded-lg text-sm cursor-pointer disabled:opacity-50"
          >
            {saving ? tf('saving', 'Saving...') : tf('startUsingStitchCraft', 'Get started')}
          </button>
        </form>
      </div>
    </div>
  );
};

export default Onboarding;
