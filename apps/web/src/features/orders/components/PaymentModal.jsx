import { MdClose, MdPayments } from 'react-icons/md';
import FieldError from '../../../components/common/FieldError';
import Dropdown from '../../../components/common/Dropdown';
import { useLocalizedValidators } from '../../../hooks/useLocalizedValidators';

export const PaymentModal = ({
  isOpen,
  onClose,
  balanceAmount,
  payAmount,
  setPayAmount,
  payType,
  setPayType,
  payKind = 'payment',
  setPayKind,
  paymentError,
  setPaymentError,
  paymentLoading,
  onSubmit,
  tf,
}) => {
  const { validateNumber } = useLocalizedValidators();

  if (!isOpen) return null;

  const amountLabel = tf('fieldAmount', 'Amount');
  const maxHint = tf('maxAmountHint', 'Max ₹{max}').replace('{max}', balanceAmount);

  const handleAmountChange = (value) => {
    setPayAmount(value);
    if (paymentError) {
      const err = validateNumber(value, amountLabel, {
        allowZero: false,
        min: 1,
        max: balanceAmount > 0 ? balanceAmount : undefined,
      });
      setPaymentError(err);
    }
  };

  return (
    <div className="fixed inset-0 bg-black/70 backdrop-blur-xs flex items-center justify-center z-50 p-4">
      <div className="w-full max-w-[420px] bg-bg-modal border border-border-medium rounded-[24px] p-6 shadow-2xl relative text-left">
        <button
          type="button"
          onClick={onClose}
          className="absolute right-4 top-4 p-1.5 rounded-lg bg-bg-secondary border border-border-subtle text-text-muted hover:text-text-main cursor-pointer"
        >
          <MdClose className="w-5 h-5" />
        </button>

        <h3 className="text-lg font-black text-text-main flex items-center gap-2 mb-1">
          <MdPayments className="text-emerald-500 w-5 h-5" />
          {payKind === 'refund' ? tf('recordRefund', 'Record Refund') : tf('recordPayment', 'Record Payment')}
        </h3>
        <p className="text-xs text-text-muted mb-5 font-semibold">
          {tf('recordPaymentDesc', 'Payments are append-only. Use refund to return money.')}
        </p>

        <form onSubmit={onSubmit} noValidate className="flex flex-col gap-4">
          {setPayKind && (
            <div className="flex flex-col gap-1">
              <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">Type</label>
              <Dropdown
                value={payKind}
                onChange={setPayKind}
                ariaLabel="Payment Kind"
                options={[
                  { value: 'payment', label: 'Payment' },
                  { value: 'refund', label: 'Refund' },
                ]}
              />
            </div>
          )}

          <div className="flex flex-col gap-1">
            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('amountReceived', 'Amount (₹)')}</label>
            <input
              type="number"
              inputMode="decimal"
              value={payAmount}
              onChange={(e) => handleAmountChange(e.target.value)}
              placeholder={maxHint}
              aria-invalid={Boolean(paymentError)}
              className={`w-full px-4 py-2.5 bg-bg-input border ${paymentError ? 'border-color-accent-pink' : 'border-border-medium'} rounded-xl text-text-main outline-none focus:border-color-accent-purple text-sm transition-all font-black placeholder:text-text-muted/50`}
            />
            <FieldError message={paymentError} />
          </div>

          <div className="flex flex-col gap-1">
            <label className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('paymentMode', 'Payment Mode')}</label>
            <Dropdown
              value={payType}
              onChange={setPayType}
              ariaLabel={tf('paymentMode', 'Payment Mode')}
              options={[
                { value: 'cash', label: `Cash` },
                { value: 'upi', label: `UPI` },
                { value: 'card', label: `Card` },
                { value: 'bank', label: `Bank` },
                { value: 'other', label: `Other` },
              ]}
            />
          </div>

          <div className="flex gap-3 mt-2">
            <button
              type="button"
              onClick={onClose}
              className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer"
            >
              {tf('cancel', 'Cancel')}
            </button>
            <button
              type="submit"
              disabled={paymentLoading}
              className="flex-1 py-2.5 bg-emerald-500 text-white-forced rounded-xl font-bold text-sm shadow-lg shadow-emerald-500/20 hover:bg-emerald-600 transition-all cursor-pointer disabled:opacity-50"
            >
              {paymentLoading ? tf('saving', 'Saving...') : tf('confirmPayment', 'Confirm')}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
