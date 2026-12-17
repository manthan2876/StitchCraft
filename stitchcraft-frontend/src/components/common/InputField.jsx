
import { useId } from 'react';

export const InputField = ({
  label,
  name,
  type = 'text',
  value,
  onChange,
  placeholder,
  error,
  required = false,
  className = '',
  ...props
}) => {
  const generatedId = useId();
  const inputId = props.id || name || generatedId;
  const errorId = error ? `${inputId}-error` : undefined;
  const describedBy = [props['aria-describedby'], errorId].filter(Boolean).join(' ') || undefined;

  return (
    <div className={`flex flex-col gap-2 w-full ${className}`}>
      {label && (
        <label htmlFor={inputId} className="text-sm font-medium text-text-muted flex gap-1">
          {label}
          {required && <span aria-hidden="true" className="text-color-accent-pink">*</span>}
        </label>
      )}
      <input
        id={inputId}
        type={type}
        name={name}
        value={value}
        onChange={onChange}
        placeholder={placeholder}
        required={required}
        aria-invalid={error ? 'true' : undefined}
        aria-describedby={describedBy}
        className={`w-full px-4 py-3 bg-bg-input border rounded-xl text-text-main placeholder:text-text-muted/50 outline-none transition-all duration-200
          ${error
            ? 'border-color-accent-pink focus:border-color-accent-pink/80 focus:shadow-[0_0_10px_rgba(255,46,126,0.15)]'
            : 'border-border-medium focus:border-color-accent-purple focus:shadow-[0_0_10px_rgba(122,96,255,0.15)]'
          }`}
        {...props}
      />
      {error && <span id={errorId} role="alert" className="text-xs text-color-accent-pink font-medium">{error}</span>}
    </div>
  );
};

export default InputField;
