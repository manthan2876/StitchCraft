/* src/features/profile/hooks/useProfile.js */
import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { useAuth } from '../../../hooks/useAuth';
import { useTheme } from '../../../context/ThemeContext';
import { useLanguage } from '../../../context/LanguageContext';
import { api } from '../../../services/api';
import supabase from '../../../services/supabase';
import { unwrapData } from '../../../services/v1Adapters';
import { uploadToPrivateBucket, getSignedUrl } from '../../../services/storage';
import { useLocalizedValidators } from '../../../hooks/useLocalizedValidators';

export const useProfile = () => {
  const { user, logout, updateUser } = useAuth();
  const navigate = useNavigate();
  const { language, changeLanguage, t } = useLanguage();
  const { validateMinLength, validatePhone, validateRequired, validatePassword } = useLocalizedValidators();
  const { theme, toggleTheme } = useTheme();

  const [activeTab, setActiveTab] = useState('Profile');
  const [isEditingProfile, setIsEditingProfile] = useState(false);
  // null means no real avatar — UI should show initials
  const [avatarUrl, setAvatarUrl] = useState(null);

  // Password update states
  const [passwordForm, setPasswordForm] = useState({ currentPassword: '', newPassword: '', confirmNewPassword: '' });
  const [passwordError, setPasswordError] = useState('');
  const [passwordFieldErrors, setPasswordFieldErrors] = useState({});
  const [passwordSuccess, setPasswordSuccess] = useState('');
  const [passwordLoading, setPasswordLoading] = useState(false);

  // Data Privacy and Account Deletion States
  const [privacyAction, setPrivacyAction] = useState(null); // 'DOWNLOAD' | 'WIPE' | 'DELETE_ACCOUNT' | 'IMPORT'
  const [privacyPassword, setPrivacyPassword] = useState('');
  const [isPrivacyModalOpen, setIsPrivacyModalOpen] = useState(false);
  const [privacyError, setPrivacyError] = useState('');
  const [privacyLoading, setPrivacyLoading] = useState(false);

  const [isReasonModalOpen, setIsReasonModalOpen] = useState(false);
  const [deletionReason, setDeletionReason] = useState('');
  const [reasonLoading, setReasonLoading] = useState(false);

  // Import and Conflict Resolution States
  const [importJsonData, setImportJsonData] = useState(null);
  const [isConflictModalOpen, setIsConflictModalOpen] = useState(false);
  const [conflictsList, setConflictsList] = useState([]);
  const [resolutions, setResolutions] = useState({}); // { [id]: 'database' | 'backup' }
  const [conflictLoading, setConflictLoading] = useState(false);

  // Shop states
  const [shops, setShops] = useState([]);
  const [shopsLoading, setShopsLoading] = useState(false);
  const [isShopModalOpen, setIsShopModalOpen] = useState(false);
  const [shopModalMode, setShopModalMode] = useState('create'); // 'create' | 'edit'
  const [selectedShop, setSelectedShop] = useState(null);
  const [shopForm, setShopForm] = useState({
    shopName: '',
    phone: '',
    address: '',
    plan: 'Free',
    upiId: '',
    gstin: '',
    invoicePrefix: 'INV',
    logoUrl: '',
  });
  const [shopError, setShopError] = useState('');
  const [shopFieldErrors, setShopFieldErrors] = useState({});
  const [shopModalLoading, setShopModalLoading] = useState(false);

  const [deleteTargetShop, setDeleteTargetShop] = useState(null);
  const [deleteShopLoading, setDeleteShopLoading] = useState(false);
  const [deleteShopError, setDeleteShopError] = useState('');

  // Load Settings from LocalStorage
  const [settings, setSettings] = useState(() => {
    const saved = localStorage.getItem('stitchcraft_settings');
    const defaultSettings = {
      emailNotifications: true,
      smsNotifications: false,
      darkMode: true,
      language: 'English',
      currency: 'INR (₹)',
      dateFormat: 'DD/MM/YYYY',
      showStatsCards: true,
      showRecentOrders: true,
      showWeeklyStitching: true,
      showCalendar: true,
      showReminders: true,
    };
    if (!saved) return defaultSettings;
    try {
      const parsed = JSON.parse(saved);
      return { ...defaultSettings, ...parsed };
    } catch (_e) {
      return defaultSettings;
    }
  });

  // Save settings automatically when they change
  useEffect(() => {
    localStorage.setItem('stitchcraft_settings', JSON.stringify(settings));
  }, [settings]);

  const fetchShops = async () => {
    setShopsLoading(true);
    try {
      const res = await api.get('/me');
      const shop = unwrapData(res)?.shop;
      setShops(shop ? [{
        ...shop,
        _id: shop.id,
        shopName: shop.name,
        upiId: shop.upi_id,
      }] : []);
    } catch (err) {
      console.error('Failed to fetch shop:', err);
    } finally {
      setShopsLoading(false);
    }
  };

  useEffect(() => {
    if (activeTab === 'Shop Info') {
      fetchShops();
    }
  }, [activeTab]);

  const handleLogout = () => {
    logout();
    navigate('/login');
  };

  useEffect(() => {
    const loadAvatar = async () => {
      if (!user?.avatar || user.avatar === 'profile.png') {
        setAvatarUrl(null); // no real photo — show initials
        return;
      }
      // If it's already a full URL (e.g. stored from a previous version), use it directly
      if (user.avatar.startsWith('http')) {
        setAvatarUrl(user.avatar);
        return;
      }
      const url = await getSignedUrl('profile-images', user.avatar);
      setAvatarUrl(url || null);
    };
    loadAvatar();
  }, [user]);

  const handleAvatarChange = async (e) => {
    const file = e.target.files[0];
    if (!file) return;

    if (file.size > 1 * 1024 * 1024) {
      alert('Image size should be less than 1MB');
      return;
    }

    setShopModalLoading(true);
    try {
      const path = await uploadToPrivateBucket('profile-images', file);
      await api.patch('/me', { avatar: path });
      updateUser({ avatar: path });
      const freshUrl = await getSignedUrl('profile-images', path);
      setAvatarUrl(freshUrl || null);
    } catch (err) {
      console.error('Failed to upload photo:', err);
      alert(err.message || 'Failed to upload profile photo');
    } finally {
      setShopModalLoading(false);
    }
  };

  const handleSwitchShop = async () => {
    navigate('/dashboard');
  };

  const handleOpenCreateShopModal = () => {
    setShopForm({
      shopName: '',
      phone: '',
      address: '',
      plan: 'Free',
      upiId: '',
      gstin: '',
      invoicePrefix: 'INV',
      logoUrl: '',
    });
    setShopModalMode('create');
    setSelectedShop(null);
    setShopError('');
    setShopFieldErrors({});
    setIsShopModalOpen(true);
  };

  const handleOpenEditShopModal = (shop) => {
    setShopForm({
      shopName: shop.shopName,
      phone: shop.phone || '',
      address: shop.address || '',
      plan: shop.plan || 'Free',
      upiId: shop.upiId || '',
      gstin: shop.gstin || '',
      invoicePrefix: shop.invoicePrefix || 'INV',
      logoUrl: shop.logoUrl || '',
    });
    setShopModalMode('edit');
    setSelectedShop(shop);
    setShopError('');
    setShopFieldErrors({});
    setIsShopModalOpen(true);
  };

  const handleShopFormSubmit = async (e) => {
    e.preventDefault();
    const errors = {};
    const nameErr = validateMinLength(shopForm.shopName, 2, 'Shop name');
    if (nameErr) errors.shopName = nameErr;

    if (shopForm.phone && shopForm.phone.trim()) {
      const phoneErr = validatePhone(shopForm.phone);
      if (phoneErr) errors.phone = phoneErr;
    }

    if (Object.keys(errors).length > 0) {
      setShopFieldErrors(errors);
      setShopError('Please fix the highlighted errors.');
      return;
    }

    setShopFieldErrors({});
    setShopModalLoading(true);
    setShopError('');
    try {
      const res = await api.patch('/me', {
        name: shopForm.shopName,
        phone: shopForm.phone || '',
        address: shopForm.address || '',
        upiId: shopForm.upiId || '',
      });
      const updatedShop = unwrapData(res)?.shop;
      if (updatedShop) {
        const normalizedShop = {
          ...updatedShop,
          _id: updatedShop.id,
          shopName: updatedShop.name,
          upiId: updatedShop.upi_id,
        };
        setShops([normalizedShop]);
        updateUser({
          shopId: updatedShop.id,
          shopName: updatedShop.name,
          shop: updatedShop,
        });
      }
      setIsShopModalOpen(false);
    } catch (err) {
      setShopError(err.message || 'Failed to save shop details.');
    } finally {
      setShopModalLoading(false);
    }
  };

  const handleDeleteShopSubmit = async () => {
    setDeleteShopError('Deleting the sole shop is not supported. Use Delete Account instead.');
  };

  const handleActionClick = (type) => {
    setPrivacyAction(type);
    setPrivacyPassword('');
    setPrivacyError('');
    setPrivacyLoading(false);
    setImportJsonData(null);
    setIsPrivacyModalOpen(true);
  };

  const handleFileChange = (e) => {
    const file = e.target.files[0];
    if (!file) {
      setImportJsonData(null);
      return;
    }
    const reader = new FileReader();
    reader.onload = (event) => {
      try {
        const parsed = JSON.parse(event.target.result);
        setImportJsonData(parsed);
        setPrivacyError('');
      } catch (_err) {
        setPrivacyError('Invalid JSON file format.');
        setImportJsonData(null);
      }
    };
    reader.readAsText(file);
  };

  const performImport = async (onDuplicate = 'skip') => {
    setReasonLoading(true);
    try {
      const response = await api.post('/account/import', {
        dryRun: false,
        onDuplicate: onDuplicate === 'overwrite' ? 'overwrite' : 'skip',
        data: importJsonData,
      });
      const result = unwrapData(response);
      setIsConflictModalOpen(false);
      setIsPrivacyModalOpen(false);
      setPrivacyPassword('');
      setImportJsonData(null);
      const errCount = Array.isArray(result?.errors) ? result.errors.length : 0;
      alert(
        errCount > 0
          ? `Import completed with ${errCount} warning(s). Check console for details.`
          : 'All shop records have been successfully imported.',
      );
      window.location.reload();
    } catch (err) {
      alert(err.message || 'Import failed.');
    } finally {
      setReasonLoading(false);
    }
  };

  const handlePrivacyPasswordSubmit = async (e) => {
    e.preventDefault();
    setPrivacyError('');
    setPrivacyLoading(true);

    try {
      if (privacyAction === 'DOWNLOAD') {
        const response = await api.get('/account/export');
        const blob = new Blob([JSON.stringify(unwrapData(response), null, 2)], { type: 'application/json' });
        const url = URL.createObjectURL(blob);
        const link = document.createElement('a');
        link.href = url;
        link.download = `stitchcraft_data_${new Date().toISOString().slice(0, 10)}.json`;
        document.body.appendChild(link);
        link.click();
        document.body.removeChild(link);
        URL.revokeObjectURL(url);

        setIsPrivacyModalOpen(false);
        setPrivacyPassword('');
        alert('Data downloaded successfully!');
      } else if (privacyAction === 'WIPE') {
        setPrivacyError('Wiping all shop data directly is not available in v1.');
      } else if (privacyAction === 'DELETE_ACCOUNT') {
        setIsPrivacyModalOpen(false);
        setDeletionReason('');
        setIsReasonModalOpen(true);
      } else if (privacyAction === 'IMPORT') {
        if (!importJsonData) {
          setPrivacyError('Please select a valid StitchCraft JSON backup file.');
          return;
        }
        // Step 1: Dry-run preview against /v1/account/import
        const previewRes = await api.post('/account/import', {
          dryRun: true,
          onDuplicate: 'skip',
          data: importJsonData,
        });
        const preview = unwrapData(previewRes);
        const summary = preview?.summary || {};
        const totalInsert = Object.values(summary).reduce((s, t) => s + Number(t?.wouldInsert || 0), 0);
        const totalDupes = Object.values(summary).reduce((s, t) => s + Number(t?.duplicates || 0), 0);
        const errCount = Array.isArray(preview?.errors) ? preview.errors.length : 0;

        const proceed = window.confirm(
          `Dry-run preview:\n` +
          `• New records to insert: ${totalInsert}\n` +
          `• Existing duplicates: ${totalDupes}\n` +
          `• Validation warnings: ${errCount}\n\n` +
          `Proceed with import (skipping duplicates)?`,
        );
        if (!proceed) return;

        await performImport('skip');
      }
    } catch (err) {
      setPrivacyError(err.message || 'Request failed. Please try again.');
    } finally {
      setPrivacyLoading(false);
    }
  };

  const handleDeletionReasonSubmit = async (e) => {
    e.preventDefault();
    setReasonLoading(true);

    try {
      await api.delete('/account', { confirm: 'DELETE' });
      setIsReasonModalOpen(false);
      setPrivacyPassword('');
      alert('Your account has been deleted. You will now be logged out.');
      handleLogout();
    } catch (err) {
      alert(err.message || 'Failed to process account deletion request.');
    } finally {
      setReasonLoading(false);
    }
  };

  const handlePasswordSubmit = async (e) => {
    e.preventDefault();
    setPasswordError('');
    setPasswordSuccess('');
    const errors = {};

    const curErr = validateRequired(passwordForm.currentPassword, 'Current password');
    if (curErr) errors.currentPassword = curErr;

    const newErr = validatePassword(passwordForm.newPassword);
    if (newErr) errors.newPassword = newErr;

    if (!passwordForm.confirmNewPassword) {
      errors.confirmNewPassword = 'Confirm password is required.';
    } else if (passwordForm.newPassword !== passwordForm.confirmNewPassword) {
      errors.confirmNewPassword = 'New passwords do not match.';
    }

    if (Object.keys(errors).length > 0) {
      setPasswordFieldErrors(errors);
      setPasswordError('Please fix the highlighted errors.');
      return;
    }

    setPasswordFieldErrors({});
    setPasswordLoading(true);
    try {
      // Re-authenticate current password before allowing password change.
      if (!user?.email) {
        throw new Error('Unable to verify account email. Please sign in again.');
      }
      const { error: verifyError } = await supabase.auth.signInWithPassword({
        email: user.email,
        password: passwordForm.currentPassword,
      });
      if (verifyError) {
        throw new Error('Current password is incorrect.');
      }

      const { error } = await supabase.auth.updateUser({
        password: passwordForm.newPassword,
      });
      if (error) throw error;
      setPasswordSuccess('Password updated successfully!');
      setPasswordForm({ currentPassword: '', newPassword: '', confirmNewPassword: '' });
    } catch (err) {
      setPasswordError(err.message || 'Failed to update password.');
    } finally {
      setPasswordLoading(false);
    }
  };

  const tabKeys = ['Profile', 'Shop Info', 'Settings', 'Change Password'];
  const getTabLabel = (key) => {
    if (key === 'Profile') return t('profile');
    if (key === 'Shop Info') return t('shopsManager');
    if (key === 'Settings') return t('settings');
    if (key === 'Change Password') return t('changePassword');
    return key;
  };

  return {
    user,
    language,
    changeLanguage,
    t,
    theme,
    toggleTheme,
    activeTab,
    setActiveTab,
    isEditingProfile,
    setIsEditingProfile,
    avatarUrl,
    passwordForm,
    setPasswordForm,
    passwordError,
    passwordFieldErrors,
    setPasswordFieldErrors,
    passwordSuccess,
    passwordLoading,
    privacyAction,
    privacyPassword,
    setPrivacyPassword,
    isPrivacyModalOpen,
    setIsPrivacyModalOpen,
    privacyError,
    setPrivacyError,
    privacyLoading,
    isReasonModalOpen,
    setIsReasonModalOpen,
    deletionReason,
    setDeletionReason,
    reasonLoading,
    isConflictModalOpen,
    setIsConflictModalOpen,
    conflictsList,
    resolutions,
    setResolutions,
    conflictLoading,
    settings,
    setSettings,
    shops,
    shopsLoading,
    isShopModalOpen,
    setIsShopModalOpen,
    shopModalMode,
    shopForm,
    setShopForm,
    shopError,
    shopFieldErrors,
    setShopFieldErrors,
    setShopError,
    shopModalLoading,
    deleteTargetShop,
    setDeleteTargetShop,
    deleteShopLoading,
    deleteShopError,
    handleActionClick,
    handleFileChange,
    performImport,
    handlePrivacyPasswordSubmit,
    handleDeletionReasonSubmit,
    handlePasswordSubmit,
    handleLogout,
    handleAvatarChange,
    handleSwitchShop,
    handleOpenCreateShopModal,
    handleOpenEditShopModal,
    handleShopFormSubmit,
    handleDeleteShopSubmit,
    tabKeys,
    getTabLabel,
  };
};

export default useProfile;
