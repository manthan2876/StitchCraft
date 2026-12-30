import { useEffect, useMemo, useState } from 'react';
import {
  MdClose,
  MdChevronLeft,
  MdChevronRight,
  MdCalendarToday,
} from 'react-icons/md';
import FieldError from '../../../components/common/FieldError';
import { useLocalizedValidators } from '../../../hooks/useLocalizedValidators';

const toIsoDate = (date) => {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
};

const getLocalToday = () => {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate());
};

const MONTH_NAMES = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

const WEEKDAY_KEYS = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];

export const AlterationModal = ({
  isOpen,
  onClose,
  onConfirm,
  loading = false,
  tf,
}) => {
  const { validateDate, formatApiError } = useLocalizedValidators();
  const today = useMemo(() => getLocalToday(), [isOpen]);
  const todayIso = useMemo(() => toIsoDate(today), [today]);

  const defaultDate = useMemo(() => {
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 2);
    return toIsoDate(d);
  }, [today]);

  const [selectedIso, setSelectedIso] = useState(defaultDate);
  const [viewYear, setViewYear] = useState(today.getFullYear());
  const [viewMonth, setViewMonth] = useState(today.getMonth());
  const [error, setError] = useState('');

  useEffect(() => {
    if (!isOpen) return;
    setSelectedIso(defaultDate);
    setViewYear(today.getFullYear());
    setViewMonth(today.getMonth());
    setError('');
  }, [isOpen, defaultDate, today]);

  if (!isOpen) return null;

  const isCurrentOrPastMonth =
    viewYear < today.getFullYear() ||
    (viewYear === today.getFullYear() && viewMonth <= today.getMonth());

  const handlePrevMonth = () => {
    if (isCurrentOrPastMonth) return;
    if (viewMonth === 0) {
      setViewYear((y) => y - 1);
      setViewMonth(11);
    } else {
      setViewMonth((m) => m - 1);
    }
  };

  const handleNextMonth = () => {
    if (viewMonth === 11) {
      setViewYear((y) => y + 1);
      setViewMonth(0);
    } else {
      setViewMonth((m) => m + 1);
    }
  };

  const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
  const firstDayOffset = new Date(viewYear, viewMonth, 1).getDay();

  const calendarCells = [];
  for (let i = 0; i < firstDayOffset; i++) {
    calendarCells.push(null);
  }
  for (let day = 1; day <= daysInMonth; day++) {
    const cellDate = new Date(viewYear, viewMonth, day);
    const iso = toIsoDate(cellDate);
    calendarCells.push({
      day,
      iso,
      isPast: iso < todayIso,
      isToday: iso === todayIso,
      isSelected: iso === selectedIso,
    });
  }

  const handleSubmit = async (e) => {
    e.preventDefault();
    const err = validateDate(selectedIso, tf('fieldDueDate', 'Due date'), {
      notPast: true,
    });
    if (err) {
      setError(err);
      return;
    }
    setError('');
    try {
      await onConfirm(selectedIso);
      onClose();
    } catch (apiErr) {
      setError(formatApiError(apiErr));
    }
  };

  return (
    <div
      className="fixed inset-0 bg-black/70 backdrop-blur-xs flex items-center justify-center z-50 p-4"
      onClick={onClose}
    >
      <div
        className="w-full max-w-[380px] bg-bg-modal border border-border-medium rounded-[24px] p-6 shadow-2xl relative text-left"
        onClick={(e) => e.stopPropagation()}
      >
        <button
          type="button"
          onClick={onClose}
          className="absolute right-4 top-4 p-1.5 rounded-lg bg-bg-secondary border border-border-subtle text-text-muted hover:text-text-main cursor-pointer"
          aria-label={tf('cancel', 'Cancel')}
        >
          <MdClose className="w-5 h-5" />
        </button>

        <h3 className="text-lg font-black text-text-main flex items-center gap-2 mb-1">
          <MdCalendarToday className="text-color-accent-purple w-4.5 h-4.5" />
          {tf('alteration', 'Alteration')}
        </h3>
        <p className="text-xs text-text-muted mb-4 font-semibold">
          {tf('alterationDesc', 'Choose a new delivery date for the alteration.')}
        </p>

        <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4">
          <div className="bg-bg-secondary border border-border-subtle rounded-2xl p-4">
            {/* Month Header */}
            <div className="flex items-center justify-between mb-3">
              <button
                type="button"
                onClick={handlePrevMonth}
                disabled={isCurrentOrPastMonth}
                className="p-1.5 rounded-lg bg-bg-input border border-border-subtle text-text-main hover:border-color-accent-purple disabled:opacity-30 disabled:cursor-not-allowed cursor-pointer transition-colors"
                aria-label="Previous month"
              >
                <MdChevronLeft className="w-4 h-4" />
              </button>
              <span className="text-sm font-bold text-text-main">
                {tf(MONTH_NAMES[viewMonth].toLowerCase(), MONTH_NAMES[viewMonth])} {viewYear}
              </span>
              <button
                type="button"
                onClick={handleNextMonth}
                className="p-1.5 rounded-lg bg-bg-input border border-border-subtle text-text-main hover:border-color-accent-purple cursor-pointer transition-colors"
                aria-label="Next month"
              >
                <MdChevronRight className="w-4 h-4" />
              </button>
            </div>

            {/* Weekday Row */}
            <div className="grid grid-cols-7 gap-1 mb-1 text-center">
              {WEEKDAY_KEYS.map((key) => (
                <span
                  key={key}
                  className="text-[10px] font-bold text-text-muted uppercase py-1"
                >
                  {tf(key, key)}
                </span>
              ))}
            </div>

            {/* Days Grid */}
            <div className="grid grid-cols-7 gap-1 text-center">
              {calendarCells.map((cell, idx) =>
                cell ? (
                  <button
                    key={cell.iso}
                    type="button"
                    disabled={cell.isPast}
                    onClick={() => {
                      setSelectedIso(cell.iso);
                      setError('');
                    }}
                    className={`h-9 w-full rounded-xl text-xs font-bold transition-all tabular-nums ${
                      cell.isPast
                        ? 'text-text-muted/30 cursor-not-allowed'
                        : cell.isSelected
                          ? 'bg-color-accent-purple text-white-forced shadow-md shadow-color-accent-purple/30 cursor-pointer'
                          : cell.isToday
                            ? 'border border-color-accent-purple text-color-accent-purple hover:bg-color-accent-purple/10 cursor-pointer'
                            : 'text-text-main hover:bg-bg-hover cursor-pointer'
                    }`}
                  >
                    {cell.day}
                  </button>
                ) : (
                  <span key={`empty-${idx}`} />
                ),
              )}
            </div>
          </div>

          <div className="flex items-center justify-between px-3 py-2 rounded-xl bg-bg-input border border-border-subtle text-xs">
            <span className="text-text-muted font-semibold">
              {tf('selectAlterationDate', 'Selected date')}
            </span>
            <span className="font-black text-text-main tabular-nums">
              {selectedIso || '—'}
            </span>
          </div>

          <FieldError message={error} />

          <div className="flex gap-3 mt-1">
            <button
              type="button"
              onClick={onClose}
              className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer"
            >
              {tf('cancel', 'Cancel')}
            </button>
            <button
              type="submit"
              disabled={loading || !selectedIso || selectedIso < todayIso}
              className="flex-1 py-2.5 bg-color-accent-purple text-white-forced rounded-xl font-bold text-sm shadow-lg shadow-color-accent-purple/20 hover:opacity-90 transition-all cursor-pointer disabled:opacity-50"
            >
              {loading ? tf('saving', 'Saving...') : tf('scheduleAlteration', 'Save Date')}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default AlterationModal;
