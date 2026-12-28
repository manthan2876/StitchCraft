import { useState, useRef, useEffect, useMemo, useCallback } from 'react';
import { createPortal } from 'react-dom';
import {
  MdCalendarToday,
  MdChevronLeft,
  MdChevronRight,
  MdClose,
} from 'react-icons/md';
import { useLanguage } from '../../context/LanguageContext';

const toIsoDate = (date) => {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
};

const parseIsoDate = (iso) => {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(iso || '').trim());
  if (!m) return null;
  const d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  return Number.isNaN(d.getTime()) ? null : d;
};

const formatDisplayDate = (iso) => {
  const d = parseIsoDate(iso);
  if (!d) return '';
  const day = String(d.getDate()).padStart(2, '0');
  const month = String(d.getMonth() + 1).padStart(2, '0');
  return `${day}-${month}-${d.getFullYear()}`;
};

const MONTH_NAMES = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

const WEEKDAY_KEYS = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];

/**
 * Reusable theme-matched DatePicker replacing native OS `<input type="date">` popups.
 */
export const DatePicker = ({
  label,
  value = '',
  onChange,
  placeholder = 'DD-MM-YYYY',
  minDate,
  required = false,
  error = '',
  disabled = false,
  className = '',
  triggerClassName = '',
  id,
  name,
  allowClear = false,
}) => {
  const { t } = useLanguage();
  const tf = (key, fallback) => {
    const val = t(key);
    return !val || val === key ? fallback : val;
  };

  const today = useMemo(() => {
    const now = new Date();
    return new Date(now.getFullYear(), now.getMonth(), now.getDate());
  }, []);
  const todayIso = useMemo(() => toIsoDate(today), [today]);

  const initialDate = parseIsoDate(value) || today;
  const [open, setOpen] = useState(false);
  const [viewYear, setViewYear] = useState(initialDate.getFullYear());
  const [viewMonth, setViewMonth] = useState(initialDate.getMonth());
  const [popupStyle, setPopupStyle] = useState({});

  const triggerRef = useRef(null);
  const popupRef = useRef(null);

  const updatePosition = useCallback(() => {
    const el = triggerRef.current;
    if (!el) return;
    const rect = el.getBoundingClientRect();
    const width = 296;
    const estimatedHeight = 340;
    const spaceBelow = window.innerHeight - rect.bottom;
    const openUp = spaceBelow < estimatedHeight && rect.top > spaceBelow;

    let left = rect.left;
    const maxLeft = Math.max(8, window.innerWidth - width - 8);
    left = Math.min(Math.max(8, left), maxLeft);

    setPopupStyle({
      position: 'fixed',
      left: `${left}px`,
      width: `${width}px`,
      maxWidth: 'calc(100vw - 16px)',
      top: openUp ? undefined : `${rect.bottom + 8}px`,
      bottom: openUp ? `${window.innerHeight - rect.top + 8}px` : undefined,
      zIndex: 9999,
    });
  }, []);

  const openPicker = () => {
    if (disabled) return;
    const base = parseIsoDate(value) || today;
    setViewYear(base.getFullYear());
    setViewMonth(base.getMonth());
    setOpen(true);
  };

  const closePicker = useCallback(() => setOpen(false), []);

  useEffect(() => {
    if (!open) return undefined;
    updatePosition();

    const handleClickOutside = (e) => {
      if (
        !triggerRef.current?.contains(e.target) &&
        !popupRef.current?.contains(e.target)
      ) {
        closePicker();
      }
    };
    const handleKeyDown = (e) => {
      if (e.key === 'Escape') {
        closePicker();
        triggerRef.current?.focus();
      }
    };
    const handleScroll = (e) => {
      if (popupRef.current?.contains(e.target)) return;
      updatePosition();
    };

    document.addEventListener('mousedown', handleClickOutside);
    document.addEventListener('keydown', handleKeyDown);
    window.addEventListener('scroll', handleScroll, true);
    window.addEventListener('resize', updatePosition);

    return () => {
      document.removeEventListener('mousedown', handleClickOutside);
      document.removeEventListener('keydown', handleKeyDown);
      window.removeEventListener('scroll', handleScroll, true);
      window.removeEventListener('resize', updatePosition);
    };
  }, [open, updatePosition, closePicker]);

  const minDateObj = parseIsoDate(minDate);
  const minIso = minDateObj ? toIsoDate(minDateObj) : null;

  const isPrevMonthDisabled =
    minDateObj &&
    (viewYear < minDateObj.getFullYear() ||
      (viewYear === minDateObj.getFullYear() && viewMonth <= minDateObj.getMonth()));

  const handlePrevMonth = () => {
    if (isPrevMonthDisabled) return;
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

  const cells = [];
  for (let i = 0; i < firstDayOffset; i++) cells.push(null);
  for (let day = 1; day <= daysInMonth; day++) {
    const iso = toIsoDate(new Date(viewYear, viewMonth, day));
    cells.push({
      day,
      iso,
      isDisabled: Boolean(minIso && iso < minIso),
      isToday: iso === todayIso,
      isSelected: iso === value,
    });
  }

  const handleSelectDate = (iso) => {
    onChange?.(iso);
    closePicker();
    triggerRef.current?.focus();
  };

  const canSelectToday = !minIso || todayIso >= minIso;

  const popup = open
    ? createPortal(
        <div
          ref={popupRef}
          style={popupStyle}
          role="dialog"
          aria-label={label || 'Date picker'}
          className="bg-bg-modal border border-border-medium rounded-2xl shadow-2xl p-4 select-none"
        >
          {/* Header */}
          <div className="flex items-center justify-between mb-3">
            <button
              type="button"
              onClick={handlePrevMonth}
              disabled={isPrevMonthDisabled}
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

          {/* Weekdays */}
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

          {/* Days */}
          <div className="grid grid-cols-7 gap-1 text-center">
            {cells.map((cell, idx) =>
              cell ? (
                <button
                  key={cell.iso}
                  type="button"
                  disabled={cell.isDisabled}
                  onClick={() => handleSelectDate(cell.iso)}
                  className={`h-8 w-full rounded-xl text-xs font-bold transition-all tabular-nums ${
                    cell.isDisabled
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

          {/* Footer */}
          <div className="flex items-center justify-between mt-3 pt-2.5 border-t border-border-subtle text-xs font-bold">
            {allowClear ? (
              <button
                type="button"
                onClick={() => handleSelectDate('')}
                className="text-text-muted hover:text-color-accent-pink cursor-pointer transition-colors"
              >
                {tf('clear', 'Clear')}
              </button>
            ) : (
              <span />
            )}
            <button
              type="button"
              disabled={!canSelectToday}
              onClick={() => handleSelectDate(todayIso)}
              className="text-color-accent-purple hover:opacity-80 disabled:opacity-30 disabled:cursor-not-allowed cursor-pointer transition-opacity"
            >
              {tf('today', 'Today')}
            </button>
          </div>
        </div>,
        document.body,
      )
    : null;

  return (
    <div className={`flex flex-col gap-1.5 text-left w-full ${className}`}>
      {label && (
        <label
          htmlFor={id}
          className="text-xs font-semibold text-text-muted flex items-center gap-1"
        >
          <span>{label}</span>
          {required && (
            <span aria-hidden="true" className="text-color-accent-pink">
              *
            </span>
          )}
        </label>
      )}
      {name && <input type="hidden" name={name} value={value || ''} />}
      <button
        ref={triggerRef}
        id={id}
        type="button"
        disabled={disabled}
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-invalid={Boolean(error)}
        onClick={() => (open ? closePicker() : openPicker())}
        className={`w-full px-4 py-3 bg-bg-input border rounded-xl text-sm font-semibold flex items-center justify-between gap-2 outline-none transition-all cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed ${
          error
            ? 'border-color-accent-pink focus:border-color-accent-pink'
            : open
              ? 'border-color-accent-purple ring-2 ring-color-accent-purple/20'
              : 'border-border-medium hover:border-color-accent-purple/60 focus:border-color-accent-purple focus:ring-2 focus:ring-color-accent-purple/20'
        } ${triggerClassName}`}
      >
        <span
          className={`tabular-nums truncate ${
            value ? 'text-text-main' : 'text-text-muted/60'
          }`}
        >
          {value ? formatDisplayDate(value) : placeholder}
        </span>
        <span className="flex items-center gap-1.5 shrink-0">
          {allowClear && value && !disabled && (
            <span
              role="button"
              tabIndex={-1}
              onClick={(e) => {
                e.stopPropagation();
                onChange?.('');
              }}
              className="p-0.5 rounded hover:bg-bg-hover text-text-muted hover:text-text-main"
              aria-label="Clear date"
            >
              <MdClose className="w-3.5 h-3.5" />
            </span>
          )}
          <MdCalendarToday className="w-4 h-4 text-text-main opacity-85" />
        </span>
      </button>
      {error && (
        <span role="alert" className="text-[11px] text-color-accent-pink font-semibold">
          {error}
        </span>
      )}
      {popup}
    </div>
  );
};

export default DatePicker;
