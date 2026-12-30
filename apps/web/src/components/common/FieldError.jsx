import { MdErrorOutline } from 'react-icons/md';

export const FieldError = ({ message, className = '' }) => {
  if (!message) return null;
  return (
    <span
      role="alert"
      className={`text-[11px] text-color-accent-pink font-semibold flex items-center gap-1 mt-0.5 ${className}`}
    >
      <MdErrorOutline className="w-3.5 h-3.5 shrink-0" />
      <span>{message}</span>
    </span>
  );
};

export default FieldError;
