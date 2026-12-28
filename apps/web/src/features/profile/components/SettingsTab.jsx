/* src/features/profile/components/SettingsTab.jsx */
import Card from '../../../components/common/Card';
import Dropdown from '../../../components/common/Dropdown';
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

        <div className="flex items-center justify-between gap-3 bg-bg-input border border-border-subtle rounded-lg px-4 py-3">
          <p className="text-sm font-semibold text-text-main">{t('darkModeTheme')}</p>
          <Dropdown
            value={themePreference}
            onChange={setTheme}
            size="sm"
            align="right"
            className="w-36 shrink-0"
            ariaLabel={t('darkModeTheme')}
            triggerClassName="!bg-bg-primary"
            options={[
              { value: 'system', label: t('systemTheme') },
              { value: 'light', label: t('lightTheme') },
              { value: 'dark', label: t('darkTheme') },
            ]}
          />
        </div>

        <div className="flex items-center justify-between gap-3 bg-bg-input border border-border-subtle rounded-lg px-4 py-3">
          <p className="text-sm font-semibold text-text-main">{t('languageLabel')}</p>
          <Dropdown
            value={language}
            onChange={changeLanguage}
            size="sm"
            align="right"
            className="w-44 shrink-0"
            ariaLabel={t('languageLabel')}
            triggerClassName="!bg-bg-primary"
            options={[
              { value: 'gu', label: 'ગુજરાતી (Gujarati)' },
              { value: 'en', label: 'English' },
              { value: 'hi', label: 'हिन्दी (Hindi)' },
            ]}
          />
        </div>

        <div className="flex items-center justify-between gap-3 bg-bg-input border border-border-subtle rounded-lg px-4 py-3">
          <p className="text-sm font-semibold text-text-main">{t('dateFormat')}</p>
          <Dropdown
            value={settings.dateFormat}
            onChange={(val) => setSettings(prev => ({ ...prev, dateFormat: val }))}
            size="sm"
            align="right"
            className="w-36 shrink-0"
            ariaLabel={t('dateFormat')}
            triggerClassName="!bg-bg-primary"
            options={['DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'].map((o) => ({
              value: o,
              label: o,
            }))}
          />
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
