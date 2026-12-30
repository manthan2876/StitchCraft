import Modal from '../../../components/common/Modal';

export const DeleteOrderModal = ({
  isOpen,
  onClose,
  orderId,
  deleteError,
  deleteLoading,
  onConfirm,
  tf,
}) => {
  return (
    <Modal isOpen={isOpen} onClose={onClose} title={tf('deleteOrder', 'Delete Order')} className="max-w-[420px]">
        <p className="text-xs text-text-muted mb-4 font-semibold">
          Permanently delete order <span className="text-text-main font-bold">{orderId}</span>? This removes its recorded payments and cannot be undone.
        </p>

        {deleteError && (
          <span className="text-xs text-color-accent-pink font-bold text-center block mb-4 animate-pulse">
            {deleteError}
          </span>
        )}

        <div className="flex gap-3">
          <button
            type="button"
            onClick={onClose}
            className="flex-1 py-2.5 bg-bg-secondary border border-border-medium text-text-main rounded-xl font-bold text-sm hover:bg-bg-card-hover transition-all cursor-pointer"
          >
            {tf('cancel', 'Cancel')}
          </button>
          <button
            onClick={onConfirm}
            disabled={deleteLoading}
            className="flex-1 py-2.5 bg-rose-600 hover:bg-rose-700 text-white-forced rounded-xl font-bold text-sm shadow-lg transition-all cursor-pointer disabled:opacity-50"
          >
            {deleteLoading ? tf('deleting', 'Deleting...') : tf('deleteOrder', 'Delete Order')}
          </button>
        </div>
      </Modal>
  );
};
