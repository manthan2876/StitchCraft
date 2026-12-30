import { MdWarningAmber } from 'react-icons/md';

export const StaleEditBanner = ({ staleEdit, onReload, onDismiss }) => {
  if (!staleEdit) return null;

  return (
    <div
      role="alert"
      className="mb-4 rounded-2xl border border-amber-500/40 bg-amber-500/10 px-4 py-3 text-sm text-text-main flex flex-col sm:flex-row sm:items-center sm:justify-between gap-3"
    >
      <div className="flex items-start gap-2.5">
        <MdWarningAmber className="w-5 h-5 text-amber-500 shrink-0 mt-0.5" />
        <div>
          <p className="font-bold">
            {staleEdit.message || 'This record changed on another device, please review.'}
          </p>
          <p className="text-xs text-text-muted mt-0.5">
            Your unsent edit has been kept. Reload the latest version to compare before saving again.
          </p>
        </div>
      </div>
      <div className="flex items-center gap-2 shrink-0">
        {onReload && (
          <button
            type="button"
            onClick={onReload}
            className="px-3 py-1.5 rounded-xl bg-amber-500 text-white-forced text-xs font-bold hover:bg-amber-600 cursor-pointer"
          >
            Reload latest
          </button>
        )}
        {onDismiss && (
          <button
            type="button"
            onClick={onDismiss}
            className="px-3 py-1.5 rounded-xl border border-border-medium bg-bg-secondary text-xs font-bold text-text-main hover:bg-bg-card-hover cursor-pointer"
          >
            Keep editing
          </button>
        )}
      </div>
    </div>
  );
};

export default StaleEditBanner;
