import React, { useState, useRef, useEffect, useMemo, useCallback } from 'react';
import { createPortal } from 'react-dom';
import { MdKeyboardArrowDown, MdCheck, MdSearch } from 'react-icons/md';

/**
 * Reusable theme-matched Dropdown replacing native OS `<select>` menus.
 * Uses a portal so menus are never clipped inside modals or scrollable tables.
 */
export const Dropdown = ({
  value,
  onChange,
  options = [],
  placeholder = 'Select...',
  searchable,
  searchPlaceholder = 'Search...',
  disabled = false,
  className = '',
  triggerClassName = '',
  menuClassName = '',
  size = 'md',
  align = 'left',
  ariaLabel,
  id,
  name,
  minMenuWidth,
}) => {
  const [open, setOpen] = useState(false);
  const [search, setSearch] = useState('');
  const [highlightedIdx, setHighlightedIdx] = useState(-1);
  const [menuStyle, setMenuStyle] = useState({});

  const triggerRef = useRef(null);
  const menuRef = useRef(null);
  const searchInputRef = useRef(null);

  const normalizedOptions = useMemo(
    () =>
      (options || []).map((opt) =>
        typeof opt === 'object' && opt !== null
          ? opt
          : { value: opt, label: String(opt) },
      ),
    [options],
  );

  const selectedOption = useMemo(
    () => normalizedOptions.find((opt) => String(opt.value) === String(value)),
    [normalizedOptions, value],
  );

  const showSearch = searchable ?? normalizedOptions.length >= 8;

  const filteredOptions = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!showSearch || !q) return normalizedOptions;
    return normalizedOptions.filter(
      (opt) =>
        String(opt.label ?? '').toLowerCase().includes(q) ||
        String(opt.sublabel ?? '').toLowerCase().includes(q),
    );
  }, [normalizedOptions, search, showSearch]);

  const updatePosition = useCallback(() => {
    const el = triggerRef.current;
    if (!el) return;
    const rect = el.getBoundingClientRect();
    const estimatedMenuHeight = Math.min(filteredOptions.length * 40 + (showSearch ? 48 : 16), 280);
    const spaceBelow = window.innerHeight - rect.bottom;
    const openUp = spaceBelow < estimatedMenuHeight && rect.top > spaceBelow;
    const width = Math.max(rect.width, minMenuWidth || 150);

    let left = align === 'right' ? rect.right - width : rect.left;
    const maxLeft = Math.max(8, window.innerWidth - width - 8);
    left = Math.min(Math.max(8, left), maxLeft);

    setMenuStyle({
      position: 'fixed',
      left: `${left}px`,
      width: `${width}px`,
      maxWidth: 'calc(100vw - 16px)',
      top: openUp ? undefined : `${rect.bottom + 6}px`,
      bottom: openUp ? `${window.innerHeight - rect.top + 6}px` : undefined,
      zIndex: 9999,
    });
  }, [align, filteredOptions.length, minMenuWidth, showSearch]);

  const openMenu = useCallback(() => {
    if (disabled) return;
    const currentIdx = normalizedOptions.findIndex(
      (opt) => String(opt.value) === String(value),
    );
    setHighlightedIdx(currentIdx >= 0 ? currentIdx : 0);
    setSearch('');
    setOpen(true);
  }, [disabled, normalizedOptions, value]);

  const closeMenu = useCallback(() => {
    setOpen(false);
    setSearch('');
  }, []);

  const handleSelect = useCallback(
    (opt) => {
      if (!opt || opt.disabled) return;
      onChange?.(opt.value);
      closeMenu();
      triggerRef.current?.focus();
    },
    [onChange, closeMenu],
  );

  useEffect(() => {
    if (!open) return undefined;
    updatePosition();

    const frame = requestAnimationFrame(() => {
      if (showSearch) {
        searchInputRef.current?.focus();
      }
    });

    const handleClickOutside = (e) => {
      if (
        !triggerRef.current?.contains(e.target) &&
        !menuRef.current?.contains(e.target)
      ) {
        closeMenu();
      }
    };

    const handleScroll = (e) => {
      if (menuRef.current?.contains(e.target)) return;
      updatePosition();
    };

    const handleResize = () => updatePosition();

    document.addEventListener('mousedown', handleClickOutside);
    window.addEventListener('scroll', handleScroll, true);
    window.addEventListener('resize', handleResize);

    return () => {
      cancelAnimationFrame(frame);
      document.removeEventListener('mousedown', handleClickOutside);
      window.removeEventListener('scroll', handleScroll, true);
      window.removeEventListener('resize', handleResize);
    };
  }, [open, showSearch, updatePosition, closeMenu]);

  const handleKeyDown = (e) => {
    if (disabled) return;

    if (!open) {
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp' || e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        openMenu();
      }
      return;
    }

    if (e.key === 'Escape') {
      e.preventDefault();
      closeMenu();
      triggerRef.current?.focus();
      return;
    }

    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setHighlightedIdx((prev) =>
        filteredOptions.length === 0 ? -1 : (prev + 1) % filteredOptions.length,
      );
      return;
    }

    if (e.key === 'ArrowUp') {
      e.preventDefault();
      setHighlightedIdx((prev) =>
        filteredOptions.length === 0
          ? -1
          : (prev - 1 + filteredOptions.length) % filteredOptions.length,
      );
      return;
    }

    if (e.key === 'Home') {
      e.preventDefault();
      setHighlightedIdx(filteredOptions.length > 0 ? 0 : -1);
      return;
    }

    if (e.key === 'End') {
      e.preventDefault();
      setHighlightedIdx(filteredOptions.length > 0 ? filteredOptions.length - 1 : -1);
      return;
    }

    if (e.key === 'Enter') {
      e.preventDefault();
      if (highlightedIdx >= 0 && filteredOptions[highlightedIdx]) {
        handleSelect(filteredOptions[highlightedIdx]);
      }
    }
  };

  const sizeClasses =
    size === 'sm'
      ? 'px-2.5 py-1.5 text-xs rounded-lg gap-1.5'
      : 'px-3.5 py-2.5 text-sm rounded-xl gap-2';

  const menu = open
    ? createPortal(
        <div
          ref={menuRef}
          role="listbox"
          style={menuStyle}
          onKeyDown={handleKeyDown}
          className={`bg-bg-modal border border-border-medium rounded-xl shadow-2xl overflow-hidden backdrop-blur-md transition-all duration-150 ${menuClassName}`}
        >
          {showSearch && (
            <div className="p-2 border-b border-border-subtle">
              <div className="relative">
                <MdSearch className="w-4 h-4 text-text-muted absolute left-2.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  ref={searchInputRef}
                  type="text"
                  value={search}
                  onChange={(e) => {
                    setSearch(e.target.value);
                    setHighlightedIdx(0);
                  }}
                  placeholder={searchPlaceholder}
                  className="w-full pl-8 pr-2.5 py-1.5 bg-bg-input border border-border-subtle rounded-lg text-xs text-text-main placeholder:text-text-muted/60 outline-none focus:border-color-accent-purple"
                />
              </div>
            </div>
          )}

          <div className="max-h-60 overflow-y-auto py-1.5 px-1.5 flex flex-col gap-0.5">
            {filteredOptions.length === 0 ? (
              <div className="px-3 py-3 text-xs text-text-muted text-center font-medium">
                No matches
              </div>
            ) : (
              filteredOptions.map((opt, idx) => {
                const isSelected = String(opt.value) === String(value);
                const isHighlighted = idx === highlightedIdx;
                return (
                  <button
                    key={String(opt.value)}
                    type="button"
                    role="option"
                    aria-selected={isSelected}
                    disabled={opt.disabled}
                    onMouseEnter={() => setHighlightedIdx(idx)}
                    onClick={() => handleSelect(opt)}
                    className={`w-full text-left px-3 py-2 rounded-lg text-xs font-semibold flex items-center justify-between gap-2 transition-colors cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed ${
                      isSelected
                        ? 'bg-color-accent-purple/15 text-color-accent-purple'
                        : isHighlighted
                          ? 'bg-bg-hover text-text-main'
                          : 'text-text-main hover:bg-bg-hover'
                    } ${opt.className || ''}`}
                  >
                    <span className="flex items-center gap-2 min-w-0">
                      {opt.icon && <span className="shrink-0">{opt.icon}</span>}
                      <span className="truncate flex flex-col">
                        <span className="truncate">{opt.label}</span>
                        {opt.sublabel && (
                          <span className="text-[10px] text-text-muted font-normal truncate">
                            {opt.sublabel}
                          </span>
                        )}
                      </span>
                    </span>
                    {isSelected && (
                      <MdCheck className="w-4 h-4 shrink-0 text-color-accent-purple" />
                    )}
                  </button>
                );
              })
            )}
          </div>
        </div>,
        document.body,
      )
    : null;

  return (
    <div className={`relative ${className}`}>
      {name && <input type="hidden" name={name} value={value ?? ''} />}
      <button
        ref={triggerRef}
        id={id}
        type="button"
        disabled={disabled}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={ariaLabel}
        onClick={() => (open ? closeMenu() : openMenu())}
        onKeyDown={handleKeyDown}
        className={`w-full flex items-center justify-between bg-bg-input border border-border-medium text-text-main font-semibold outline-none transition-all cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed ${sizeClasses} ${
          open
            ? 'border-color-accent-purple ring-2 ring-color-accent-purple/20'
            : 'hover:border-color-accent-purple/60 focus:border-color-accent-purple focus:ring-2 focus:ring-color-accent-purple/20'
        } ${triggerClassName}`}
      >
        <span className="flex items-center gap-2 min-w-0 truncate">
          {selectedOption?.icon && (
            <span className="shrink-0">{selectedOption.icon}</span>
          )}
          <span
            className={`truncate ${
              selectedOption ? 'text-text-main' : 'text-text-muted'
            }`}
          >
            {selectedOption ? selectedOption.label : placeholder}
          </span>
        </span>
        <MdKeyboardArrowDown
          className={`w-4 h-4 shrink-0 text-text-muted transition-transform duration-150 ${
            open ? 'rotate-180 text-color-accent-purple' : ''
          }`}
        />
      </button>
      {menu}
    </div>
  );
};

export default Dropdown;
