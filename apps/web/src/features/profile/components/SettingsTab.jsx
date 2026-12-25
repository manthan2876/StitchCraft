/* src/features/profile/components/SettingsTab.jsx */
import Card from '../../../components/common/Card';
import { MdPalette, MdCloudDownload, MdDelete } from 'react-icons/md';
import { useTheme } from '../../../context/ThemeContext';

export const SettingsTab = ({
  settings,
  setSettings,
  language,
  changeLanguage,
  handleActionClick,
  t,
}) => {
  const { themePreference, setTheme } = useTheme();

  return (
    <Card className="flex flex-col gap-6">
      <div className="border-b border-border-subtle pb-4">
        <h3 className="text-base font-bold text-text-main">{t('preferences')}</h3>
        <p className="text-xs text-text-muted mt-0.5">{t('preferencesSub')}</p>
      </div>

      {/* Display & Appearance */}
      <div className="flex flex-col gap-3">
        <p className="text-xs font-bold text-text-muted uppercase tracking-wider flex items-center gap-1.5">
          <MdPalette className="w-4 h-4 text-color-accent-purple" /> {t('display')}
        </p>

        <div className="flex items-center justify-between bg-bg-input border border-border-subtle rounded-lg px-4 py-3">
          <p className="text-sm font-semibold text-text-main">{t('darkModeTheme')}</p>
          <select
            value={themePreference}
            onChange={(e) => setTheme(e.target.value)}
            className="bg-bg-primary border border-border-medium rounded-lg px-3 py-1.5 text-xs text-text-main outline-none focus:border-color-accent-purple cursor-pointer"
          >
            <option value="system">{t('systemTheme')}</option>
            <option value="light">{t('lightTheme')}</option>
            <option value="dark">{t('darkTheme')}</option>
          </select>
        </div>

        <div className="flex items-center justify-between bg-bg-input border border-border-subtle rounded-lg px-4 py-3">
          <p className="text-sm font-semibold text-text-main">{t('languageLabel')}</p>
          <select
            value={language}
            onChange={(e) => changeLanguage(e.target.value)}
            className="bg-bg-primary border border-border-medium rounded-lg px-3 py-1.5 text-xs text-text-main outline-none focus:border-color-accent-purple cursor-pointer"
          >
            <option value="gu">ગુજરાતી (Gujarati)</option>
            <option value="en">English</option>
            <option value="hi">हिन्दी (Hindi)</option>
          </select>
        </div>

        <div className="flex items-center justify-between bg-bg-input border border-border-subtle rounded-lg px-4 py-3">
          <p className="text-sm font-semibold text-text-main">{t('dateFormat')}</p>
          <select
            value={settings.dateFormat}
            onChange={(e) => setSettings(prev => ({ ...prev, dateFormat: e.target.value }))}
            className="bg-bg-primary border border-border-medium rounded-lg px-3 py-1.5 text-xs text-text-main outline-none focus:border-color-accent-purple cursor-pointer"
          >
            {['DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'].map(o => (
              <option key={o} value={o}>{o}</option>
            ))}
          </select>
        </div>
      </div>

      {/* Account Actions (only supported v1 endpoints) */}
      <div className="border border-border-medium bg-bg-primary rounded-xl p-4 flex flex-col gap-3">
        <p className="text-xs font-bold text-color-accent-pink uppercase tracking-wider">{t('accountActions')}</p>

        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 bg-bg-secondary border border-border-subtle rounded-lg p-4">
          <div className="flex-1">
            <p className="text-sm font-bold text-text-main">{t('downloadData')}</p>
            <p className="text-xs text-text-muted mt-0.5">{t('downloadDataDesc')}</p>
          </div>
          <button
            type="button"
            onClick={() => handleActionClick('DOWNLOAD')}
            className="px-4 py-2 bg-bg-primary border border-border-medium text-text-main rounded-lg text-xs font-semibold hover:bg-bg-hover transition-colors cursor-pointer whitespace-nowrap flex items-center gap-1.5"
          >
            <MdCloudDownload className="w-4 h-4 text-color-accent-purple" />
            {t('downloadData')}
          </button>
        </div>

        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 bg-bg-secondary border border-color-accent-pink/40 rounded-lg p-4">
          <div className="flex-1">
            <p className="text-sm font-bold text-color-accent-pink">{t('deleteAccount')}</p>
            <p className="text-xs text-text-muted mt-0.5">{t('deleteAccountDesc')}</p>
          </div>
          <button
            type="button"
            onClick={() => handleActionClick('DELETE_ACCOUNT')}
            className="px-4 py-2 bg-color-accent-pink text-white-forced rounded-lg text-xs font-semibold transition-colors cursor-pointer whitespace-nowrap flex items-center gap-1.5"
          >
            <MdDelete className="w-4 h-4" />
            {t('deleteAccount')}
          </button>
        </div>
      </div>
    </Card>
  );
};

export default SettingsTab;
