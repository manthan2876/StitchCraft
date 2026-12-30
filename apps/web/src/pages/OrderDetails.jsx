/* src/pages/OrderDetails.jsx */
import { useState } from 'react';
import { useNavigate, Link } from 'react-router-dom';
import Card from '../components/common/Card';
import Dropdown from '../components/common/Dropdown';
import {
  MdArrowBack, MdPhone, MdEdit, MdDelete,
  MdOutlineInventory, MdAssignmentInd, MdBookmarkBorder, MdCameraAlt,
  MdPayments, MdLocalShipping
} from 'react-icons/md';
import { FaWhatsapp } from 'react-icons/fa';
import { useLanguage } from '../context/LanguageContext';
import { formatCurrency, formatDate } from '../utils/formatters';
import { buildOrderUpdateMessage, formatWhatsAppPhone, openWhatsApp } from '../utils/whatsapp';
import { useOrderDetails } from '../features/orders/hooks/useOrderDetails';
import { PaymentModal } from '../features/orders/components/PaymentModal';
import { DeleteOrderModal } from '../features/orders/components/DeleteOrderModal';
import { AlterationModal } from '../features/orders/components/AlterationModal';
import StaleEditBanner from '../components/common/StaleEditBanner';

export const OrderDetails = () => {
  const navigate = useNavigate();
  const { t, language } = useLanguage();
  const [isAlterationModalOpen, setIsAlterationModalOpen] = useState(false);
  const [alterationLoading, setAlterationLoading] = useState(false);

  const {
    order,
    loading,
    maapSignedUrl,
    staleEdit,
    dismissStaleEdit,
    isPaymentModalOpen,
    setIsPaymentModalOpen,
    payAmount,
    setPayAmount,
    payType,
    setPayType,
    payKind,
    setPayKind,
    paymentLoading,
    paymentError,
    setPaymentError,
    isDeleteModalOpen,
    setIsDeleteModalOpen,
    deleteLoading,
    deleteError,
    handleRecordPayment,
    handleDeleteOrder,
    handleCancelOrder,
    handleCreateShareLink,
    handleRevokeShareLink,
    hasActiveShareLink,
    handleAlterGarment,
    handleStatusChange,
    noteText,
    setNoteText,
    noteLoading,
    noteError,
    handleAddNote,
    fetchError,
    refetchOrder,
  } = useOrderDetails();

  // Translation helper with fallback
  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  if (loading) {
    return <div className="w-full py-12 text-center text-sm text-text-muted">{tf('loadingOrder', 'Loading order...')}</div>;
  }

  if (!order) {
    const isForbidden = fetchError?.toLowerCase().includes('forbidden');
    return (
      <Card className="flex flex-col items-center justify-center py-12 text-center gap-4">
        <h4 className="text-sm font-bold text-text-main">
          {isForbidden ? (tf('accessDenied', 'Access Denied')) : tf('recordNotFound', 'Record Not Found')}
        </h4>
        <p className="text-xs text-text-muted font-semibold max-w-md">
          {fetchError || tf('orderNotFoundDesc', 'Order details could not be found.')}
        </p>
        <div className="flex items-center gap-2">
          {refetchOrder && (
            <button onClick={refetchOrder} className="px-4 py-2 rounded-xl text-xs font-bold border border-border-subtle bg-bg-card hover:bg-bg-hover text-text-main cursor-pointer transition-all">
              <span>{tf('retry', 'Retry')}</span>
            </button>
          )}
          <button onClick={() => navigate('/orders')} className="btn-tactile cursor-pointer">
            <span className="text-white-forced">{tf('backToRegistry', 'Back to Registry')}</span>
          </button>
        </div>
      </Card>
    );
  }

  const totalValue = order.price;
  const balanceAmount = order.payment
    ? Math.max(0, order.payment.totalAmount - order.payment.paidAmount)
    : totalValue;

  const isFullyPaid = balanceAmount === 0;
  const statusList = ['Pending', 'Stitching', 'Ready', 'Delivered', 'Cancelled'];

  const getStatusBadgeClass = (status) => {
    switch (status) {
      case 'Pending': return 'bg-amber-500/10 text-amber-500 border border-amber-500/20';
      case 'Stitching': return 'bg-purple-500/10 text-purple-500 border border-purple-500/20';
      case 'Ready': return 'bg-emerald-500/10 text-emerald-500 border border-emerald-500/20';
      case 'Delivered': return 'bg-gray-500/10 text-gray-500 border border-gray-500/20';
      case 'Cancelled': return 'bg-rose-500/10 text-rose-500 border border-rose-500/20';
      default: return 'bg-bg-hover text-text-muted border border-border-subtle';
    }
  };

  return (
    <div className="flex flex-col gap-6 select-none max-w-5xl mx-auto text-left">
      <StaleEditBanner
        staleEdit={staleEdit}
        onReload={refetchOrder}
        onDismiss={dismissStaleEdit}
      />
      {/* Header Actions */}
      <div className="flex items-center justify-between">
        <Link to="/orders" className="flex items-center gap-1.5 text-xs text-text-muted hover:text-text-main font-bold transition-colors">
          <MdArrowBack className="w-4 h-4" />
          <span>{tf('backToOrders', 'Back to Orders')}</span>
        </Link>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={async () => {
              const url = await handleCreateShareLink();
              if (url) alert(`${tf('shareLinkCopied', 'Invoice link copied:')}\n${url}`);
            }}
            className="px-3.5 py-1.5 bg-bg-secondary hover:bg-bg-card-hover text-text-main border border-border-medium font-semibold rounded-lg text-xs cursor-pointer flex items-center gap-1.5"
          >
            <FaWhatsapp className="w-3.5 h-3.5 text-color-accent-emerald" />
            <span>{tf('shareInvoice', 'Share link')}</span>
          </button>
          <button
            type="button"
            onClick={() => setIsAlterationModalOpen(true)}
            className="px-3.5 py-1.5 bg-bg-secondary hover:bg-bg-card-hover text-color-accent-purple border border-border-medium font-semibold rounded-lg text-xs cursor-pointer"
          >
            {tf('alteration', 'Alteration')}
          </button>
          <button
            type="button"
            onClick={handleCancelOrder}
            className="px-3.5 py-1.5 bg-bg-secondary hover:bg-bg-card-hover text-color-accent-amber border border-border-medium font-semibold rounded-lg text-xs cursor-pointer"
          >
            {tf('cancelOrder', 'Cancel order')}
          </button>
          {hasActiveShareLink && (
            <button
              type="button"
              onClick={handleRevokeShareLink}
              className="px-3.5 py-1.5 bg-bg-secondary hover:bg-bg-card-hover text-text-muted border border-border-subtle font-semibold rounded-lg text-xs cursor-pointer"
            >
              {tf('revokeLink', 'Revoke link')}
            </button>
          )}
          <Link
            to={`/orders/${order._id}/edit`}
            className="px-3.5 py-1.5 bg-bg-secondary hover:bg-bg-card-hover text-text-main border border-border-medium hover:border-color-accent-purple/50 font-bold rounded-lg text-xs cursor-pointer flex items-center gap-1 transition-all"
          >
            <MdEdit className="w-3.5 h-3.5 text-color-accent-purple" />
            <span>{tf('editOrder', 'Edit Order')}</span>
          </Link>
          <button
            onClick={() => setIsDeleteModalOpen(true)}
            className="px-3.5 py-1.5 bg-rose-500/10 hover:bg-rose-500/20 text-rose-500 border border-rose-500/20 font-bold rounded-xl shadow-lg text-xs cursor-pointer flex items-center gap-1 transition-all"
          >
            <MdDelete className="w-3.5 h-3.5 text-color-accent-pink" />
            <span>{tf('deleteOrder', 'Delete Order')}</span>
          </button>
        </div>
      </div>

      {/* Main Order Overview Card */}
      <Card className="flex flex-col md:flex-row justify-between items-start md:items-center gap-6">
        <div className="flex items-center gap-4">
          <div className="w-16 h-16 rounded-2xl bg-color-accent-purple/20 text-color-accent-purple flex items-center justify-center font-black text-2xl shadow-inner shrink-0">
            {order.apparelType ? order.apparelType[0].toUpperCase() : 'O'}
          </div>
          <div>
            <div className="flex items-center gap-2.5 flex-wrap">
              <h3 className="text-xl font-bold text-text-main tracking-wide">
                {tf('apparel' + order.apparelType, order.apparelType)}
              </h3>
              <span className="px-2.5 py-0.5 text-[10px] font-black bg-bg-secondary text-text-main rounded-md border border-border-subtle uppercase tracking-wider">
                {order.orderId}
              </span>
            </div>
            <p className="text-xs text-text-muted mt-1.5 font-semibold">
              {tf('customer', 'Customer')}: <Link to={`/customers/${order.customerId || order.customer?._id || order.customer}`} className="text-color-accent-purple hover:underline font-extrabold">{order.customerName}</Link>
            </p>
          </div>
        </div>

        {/* Status Dropdown */}
        <div className="flex flex-col gap-1 w-full md:w-auto min-w-[160px]">
          <label className="text-[9px] font-bold text-text-muted uppercase tracking-wider">{tf('productionStatus', 'Production Status')}</label>
          <Dropdown
            value={order.status}
            onChange={handleStatusChange}
            size="sm"
            align="right"
            ariaLabel={tf('productionStatus', 'Production Status')}
            triggerClassName={`!font-black ${getStatusBadgeClass(order.status)}`}
            options={statusList.map((s) => ({
              value: s,
              label: tf('status' + s, s),
            }))}
          />
        </div>
      </Card>

      {/* Three Column Info Layout */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        {/* Left Column: Order details & fabrication */}
        <div className="lg:col-span-2 flex flex-col gap-6">
          {/* Order Specifications Card */}
          <Card className="flex flex-col gap-5">
            <h3 className="text-sm font-black text-text-main uppercase tracking-wider border-b border-border-subtle pb-3">
              📐 {tf('orderSpecifications', 'Order Specifications')}
            </h3>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-5">
              <div className="flex flex-col gap-1">
                <span className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('fabricType', 'Fabric Description')}</span>
                <span className="text-sm font-semibold text-text-main">{order.fabric || tf('notSpecified', 'Not specified')}</span>
              </div>
              <div className="flex flex-col gap-1">
                <span className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('orderDate', 'Order Placement')}</span>
                <span className="text-sm font-semibold text-text-main">{formatDate(order.date)}</span>
              </div>
            </div>

            {/* Booked Garments / Multi-Item Breakdown */}
            {order.items && order.items.length > 0 && (
              <div className="flex flex-col gap-3 p-4 bg-bg-secondary border border-border-subtle rounded-2xl">
                <div className="flex items-center justify-between">
                  <h4 className="text-xs font-bold text-text-main uppercase tracking-wider">{tf('bookedGarments', 'Booked Garments / Items')}</h4>
                  <span className="text-[10px] font-bold text-color-accent-purple bg-color-accent-purple/10 px-2 py-0.5 rounded-full">
                    {order.items.length} {order.items.length === 1 ? 'Garment' : 'Garments'}
                  </span>
                </div>
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead>
                      <tr className="border-b border-border-subtle text-[10px] text-text-muted font-bold uppercase">
                        <th className="pb-2">{tf('garment', 'Garment')}</th>
                        <th className="pb-2">{tf('productionStatus', 'Status')}</th>
                        <th className="pb-2 text-center">{tf('qty', 'Qty')}</th>
                        <th className="pb-2 text-right">{tf('unitPrice', 'Price')}</th>
                        <th className="pb-2 text-right">{tf('total', 'Total')}</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-border-subtle/50">
                      {order.items.map((it, idx) => {
                        const garmentNote = it.notes || it.fabric || '';
                        const liningAmt = Number(it.liningAmount || 0);
                        const rowTotal = (Number(it.price || 0) * Number(it.quantity || 1)) + liningAmt;
                        return (
                          <tr key={it.id || idx}>
                            <td className="py-2.5 pr-2">
                              <span className="font-semibold text-text-main capitalize">{tf('apparel' + it.name, it.name || it.apparelType)}</span>
                              {garmentNote ? (
                                <span className="block text-[10px] text-text-muted mt-0.5 whitespace-pre-wrap">
                                  {tf('notes', 'Note')}: {garmentNote}
                                </span>
                              ) : (
                                <span className="block text-[10px] text-text-muted/60 mt-0.5">
                                  {tf('noNotes', 'No note')}
                                </span>
                              )}
                              {liningAmt > 0 && (
                                <span className="block text-[10px] text-color-accent-pink font-semibold mt-0.5">
                                  {tf('astarLining', 'Lining')}: {formatCurrency(liningAmt)}
                                </span>
                              )}
                            </td>
                            <td className="py-2.5 pr-2">
                              <span className={`px-2 py-0.5 rounded-md text-[10px] font-bold ${getStatusBadgeClass(it.status || order.status)}`}>
                                {tf('status' + (it.status || order.status), it.status || order.status)}
                              </span>
                            </td>
                            <td className="py-2.5 text-center text-text-muted">{it.quantity || 1}</td>
                            <td className="py-2.5 text-right font-medium text-text-main">{formatCurrency(it.price)}</td>
                            <td className="py-2.5 text-right font-bold text-text-main">{formatCurrency(rowTotal)}</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>
            )}

            {/* Lining / Astar Charge (stitchcraft_v2 lining_paise) */}
            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 p-4 bg-bg-secondary border border-border-subtle rounded-2xl">
              <div className="flex items-center gap-3">
                <div className="w-10 h-10 rounded-xl bg-color-accent-pink/10 flex items-center justify-center text-color-accent-pink">
                  <MdOutlineInventory className="w-5 h-5" />
                </div>
                <div>
                  <h4 className="text-xs font-bold text-text-main">{tf('astarLining', 'Lining / Astar')}</h4>
                  <p className="text-[10px] text-text-muted font-medium mt-0.5">
                    {order.hasLining
                      ? formatCurrency(order.liningAmount)
                      : tf('notRequired', 'No lining needed')}
                  </p>
                </div>
              </div>
              <div className="self-start sm:self-auto">
                {order.hasLining ? (
                  <span style={{ whiteSpace: 'nowrap' }} className="px-2.5 py-1 text-xs font-bold bg-color-accent-pink/10 text-color-accent-pink border border-color-accent-pink/20 rounded-md">
                    {formatCurrency(order.liningAmount)}
                  </span>
                ) : (
                  <span style={{ whiteSpace: 'nowrap' }} className="px-2.5 py-1 text-[10px] font-bold uppercase tracking-wider bg-bg-hover text-text-muted border border-border-subtle rounded-md">
                    {tf('noVal', 'No')}
                  </span>
                )}
              </div>
            </div>
          </Card>

          {/* Customer Sizing / Maap Details */}
          <Card className="flex flex-col gap-5">
            <div className="flex flex-col gap-2 sm:flex-row sm:items-center justify-between border-b border-border-subtle pb-3">
              <h3 className="text-sm font-black text-text-main uppercase tracking-wider">
                📏 {tf('measurementsOrMaap', 'Measurements / Sizing')}
              </h3>
              <span className="self-start sm:self-auto text-[10px] font-black uppercase tracking-widest px-2.5 py-0.5 rounded bg-bg-secondary border border-border-subtle text-text-muted whitespace-nowrap">
                {order.measurementType === 'Maap' ? `🧵 ${tf('customMaap', 'Custom Maap')}` : `📐 ${tf('dimensions', 'Dimensions')}`}
              </span>
            </div>

            {order.measurementType === 'Maap' ? (
              <div className="flex flex-col items-center justify-center py-6 border-2 border-dashed border-border-subtle rounded-2xl gap-3 text-center">
                {maapSignedUrl ? (
                  <div className="relative group max-w-sm rounded-xl overflow-hidden shadow-md">
                    <img src={maapSignedUrl} alt="Maap Pattern" className="max-h-80 object-contain mx-auto" />
                    <a
                      href={maapSignedUrl}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="absolute inset-0 bg-black/40 opacity-0 group-hover:opacity-100 flex items-center justify-center text-white-forced font-bold text-xs transition-opacity cursor-pointer"
                    >
                      Open Full Size ↗
                    </a>
                  </div>
                ) : (
                  <>
                    <MdCameraAlt className="w-10 h-10 text-text-muted" />
                    <div>
                      <h4 className="text-xs font-bold text-text-main">{tf('noMaapImage', 'No reference Maap image uploaded.')}</h4>
                      <p className="text-[10px] text-text-muted mt-0.5">{tf('noMaapImageDesc', 'Edit order to upload a picture of the customer\'s sample garment.')}</p>
                    </div>
                  </>
                )}
              </div>
            ) : (() => {
              const snapshotValues = order.measurementsSnapshot?.values && typeof order.measurementsSnapshot.values === 'object'
                ? order.measurementsSnapshot.values
                : null;
              const flatEntries = snapshotValues
                ? Object.entries(snapshotValues).filter(([k, v]) => k !== 'notes' && v !== undefined && v !== null && String(v).trim() !== '')
                : [];
              const snapshotNotes = snapshotValues?.notes || order.measurementsSnapshot?.others || order.measurements?.others || '';
              const shirtObj = order.measurementsSnapshot?.shirt || order.measurements?.shirt;
              const pantObj = order.measurementsSnapshot?.pant || order.measurements?.pant;
              const hasShirt = shirtObj && Object.values(shirtObj).some(v => v > 0);
              const hasPant = pantObj && Object.values(pantObj).some(v => v > 0);
              const hasAnyMeasurements = flatEntries.length > 0 || hasShirt || hasPant;

              return (
                <div className="flex flex-col gap-6">
                  {hasAnyMeasurements ? (
                    <>
                      {flatEntries.length > 0 && (
                        <div className="flex flex-col gap-3">
                          <h4 className="text-xs font-bold text-text-main uppercase tracking-wider border-b border-border-subtle pb-1.5">
                            {Array.isArray(order.measurementsSnapshot?.garmentTypes) && order.measurementsSnapshot.garmentTypes.length > 0
                              ? `${order.measurementsSnapshot.garmentTypes.map((gt) => tf('apparel' + gt, gt)).join(' + ')} ${tf('measurements', 'Measurements')}`
                              : (order.measurementsSnapshot?.garmentType
                                ? `${tf('apparel' + order.measurementsSnapshot.garmentType, order.measurementsSnapshot.garmentType)} ${tf('measurements', 'Measurements')}`
                                : tf('measurements', 'Measurements'))}
                          </h4>
                          <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 gap-2.5">
                            {flatEntries.map(([field, val]) => (
                              <div key={`m-${field}`} className="bg-bg-secondary px-2.5 py-2 border border-border-subtle rounded-xl flex flex-col items-center">
                                <span className="text-[9px] font-bold text-text-muted uppercase tracking-wider">{tf(field, field)}</span>
                                <span className="text-sm font-black text-text-main mt-0.5">{val}"</span>
                              </div>
                            ))}
                          </div>
                        </div>
                      )}

                      {(hasShirt || hasPant) && (
                        <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                          {hasShirt && (
                            <div className="flex flex-col gap-3">
                              <h4 className="text-xs font-bold text-text-main uppercase tracking-wider border-b border-border-subtle pb-1.5">{tf('shirtParameters', 'Shirt Parameters')}</h4>
                              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5">
                                {Object.entries(shirtObj).map(([field, val]) => val > 0 && (
                                  <div key={`s-${field}`} className="bg-bg-secondary px-2.5 py-2 border border-border-subtle rounded-xl flex flex-col items-center">
                                    <span className="text-[9px] font-bold text-text-muted uppercase tracking-wider">{tf(field, field)}</span>
                                    <span className="text-sm font-black text-text-main mt-0.5">{val}"</span>
                                  </div>
                                ))}
                              </div>
                            </div>
                          )}

                          {hasPant && (
                            <div className="flex flex-col gap-3">
                              <h4 className="text-xs font-bold text-text-main uppercase tracking-wider border-b border-border-subtle pb-1.5">{tf('pantParameters', 'Pant Parameters')}</h4>
                              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5">
                                {Object.entries(pantObj).map(([field, val]) => val > 0 && (
                                  <div key={`p-${field}`} className="bg-bg-secondary px-2.5 py-2 border border-border-subtle rounded-xl flex flex-col items-center">
                                    <span className="text-[9px] font-bold text-text-muted uppercase tracking-wider">{tf(field, field)}</span>
                                    <span className="text-sm font-black text-text-main mt-0.5">{val}"</span>
                                  </div>
                                ))}
                              </div>
                            </div>
                          )}
                        </div>
                      )}
                    </>
                  ) : (
                    <div className="text-center py-6 text-xs text-text-muted font-bold">
                      {tf('noMeasurementsRecorded', 'No specific measurements recorded on this order yet.')}
                    </div>
                  )}

                  {snapshotNotes && (
                    <div className="bg-bg-secondary border border-border-subtle rounded-xl p-4 text-xs">
                      <span className="font-bold text-color-accent-purple flex items-center gap-1 uppercase tracking-wider mb-2">
                        <MdBookmarkBorder /> {tf('specialSewingNotes', 'Special Sewing Notes')}
                      </span>
                      <p className="text-text-main opacity-80 italic">"{snapshotNotes}"</p>
                    </div>
                  )}
                </div>
              );
            })()}
          </Card>
        </div>

        {/* Right Column: Payments & Deliveries */}
        <div className="flex flex-col gap-6">
          {/* Payment Card */}
          <Card className="flex flex-col gap-5 border-l-4 border-l-emerald-500">
            <div className="flex items-center justify-between border-b border-border-subtle pb-3">
              <h3 className="text-sm font-black text-text-main uppercase tracking-wider">
                💰 {tf('billingOverview', 'Billing Overview')}
              </h3>
              <span className={`px-2 py-0.5 rounded text-[9px] font-black uppercase tracking-wider ${isFullyPaid
                  ? 'bg-emerald-500/10 text-emerald-500 border border-emerald-500/20'
                  : 'bg-amber-500/10 text-amber-500 border border-amber-500/20'
                }`}>
                {isFullyPaid ? tf('fullyPaid', 'Fully Paid') : tf('pendingBalance', 'Pending Balance')}
              </span>
            </div>

            <div className="flex flex-col gap-3.5">
              <div className="flex items-center justify-between text-xs">
                <span className="text-text-muted font-bold">{tf('totalPrice', 'Total Price')}</span>
                <span className="font-black text-text-main text-sm">{formatCurrency(order.payment?.totalAmount || order.price)}</span>
              </div>
              <div className="flex items-center justify-between text-xs">
                <span className="text-text-muted font-bold">{tf('advancePaid', 'Paid So Far')}</span>
                <span className="font-black text-emerald-500 text-sm">{formatCurrency(order.payment?.paidAmount || 0)}</span>
              </div>
              <div className="flex items-center justify-between border-t border-border-subtle pt-3 text-xs">
                <span className="text-text-muted font-extrabold">{tf('balanceDue', 'Balance Due')}</span>
                <span className="font-black text-rose-500 text-base">{formatCurrency(balanceAmount)}</span>
              </div>
            </div>

            {order.payment?.paymentType && (
              <div className="text-[10px] text-text-muted font-bold flex items-center gap-1 uppercase tracking-wider bg-bg-secondary p-2 rounded border border-border-subtle">
                <MdPayments className="text-color-accent-purple" /> {tf('latestPaymentMode', 'Payment Mode')}: {order.payment.paymentType}
              </div>
            )}

            {!isFullyPaid && (
              <button
                onClick={() => setIsPaymentModalOpen(true)}
                className="w-full mt-2 py-2.5 bg-emerald-500 text-white-forced rounded-xl font-bold text-sm shadow-lg shadow-emerald-950/20 hover:bg-emerald-600 transition-all flex items-center justify-center gap-1.5 cursor-pointer"
              >
                <MdPayments className="w-4 h-4 text-white-forced" />
                <span>{tf('recordPayment', 'Record Payment')}</span>
              </button>
            )}

            {(() => {
              const paymentRows = Array.isArray(order.payments)
                ? order.payments
                : (Array.isArray(order.transactions) ? order.transactions : []);
              if (paymentRows.length === 0) return null;
              return (
                <div className="mt-4 pt-4 border-t border-border-subtle flex flex-col gap-2">
                  <span className="text-[10px] font-bold text-text-muted uppercase tracking-wider">{tf('paymentHistory', 'Payment History')}</span>
                  <div className="flex flex-col gap-2 max-h-48 overflow-y-auto pr-1">
                    {paymentRows.map((tx, idx) => {
                      const isRefund = String(tx.kind || tx.type || '').toLowerCase() === 'refund';
                      const amountValue = tx.amount !== undefined
                        ? Number(tx.amount)
                        : Number(tx.amount_paise || 0) / 100;
                      const dateValue = tx.paid_at || tx.date || tx.created_at;
                      return (
                        <div key={tx.id || tx._id || idx} className="flex justify-between items-center bg-bg-secondary/60 border border-border-subtle/40 rounded-xl p-2.5 text-[11px] font-semibold text-text-main">
                          <div className="flex flex-col gap-0.5">
                            <span className="font-bold capitalize">{tx.method || tx.paymentType || 'Cash'}</span>
                            <span className="text-[9px] text-text-muted">{dateValue ? new Date(dateValue).toLocaleDateString() : ''}</span>
                          </div>
                          <span className={isRefund ? 'text-rose-500 font-extrabold' : 'text-emerald-500 font-extrabold'}>
                            {isRefund ? '-' : '+'}{formatCurrency(amountValue)}
                          </span>
                        </div>
                      );
                    })}
                  </div>
                </div>
              );
            })()}
          </Card>

          {/* Delivery Card */}
          <Card className="flex flex-col gap-5 border-l-4 border-l-blue-500">
            <div className="flex items-center justify-between border-b border-border-subtle pb-3">
              <h3 className="text-sm font-black text-text-main uppercase tracking-wider">
                📦 {tf('deliveryStatus', 'Delivery Tracking')}
              </h3>
              <span className={`px-2 py-0.5 rounded text-[9px] font-black uppercase tracking-wider ${order.delivery?.status === 'Delivered'
                  ? 'bg-emerald-500/10 text-emerald-500 border border-emerald-500/20'
                  : 'bg-blue-500/10 text-blue-500 border border-blue-500/20'
                }`}>
                {order.delivery?.status === 'Delivered' ? tf('delivered', 'Delivered') : tf('statusPending', 'Pending')}
              </span>
            </div>

            <div className="flex flex-col gap-3.5 text-xs font-semibold text-text-muted">
              <div className="flex items-center justify-between">
                <span>{tf('deliveryDeadline', 'Delivery Deadline')}</span>
                <span className="text-text-main font-bold">{formatDate(order.deliveryDate)}</span>
              </div>

              {order.delivery?.deliveredBy && (
                <div className="flex items-center justify-between border-t border-border-subtle pt-3">
                  <span>{tf('deliveredBy', 'Handled By')}</span>
                  <span className="text-text-main font-bold">{order.delivery.deliveredBy}</span>
                </div>
              )}

              {order.delivery?.status !== 'Delivered' && (
                <div className="p-3.5 bg-bg-secondary border border-border-subtle rounded-xl flex items-center gap-3 mt-1">
                  <MdLocalShipping className="text-color-accent-blue w-5 h-5 shrink-0" />
                  <p className="text-[10px] leading-relaxed">
                    {tf('deliveryDisclaimer', 'Maintain stitching flow coordinates to deliver items on time.')}
                  </p>
                </div>
              )}
            </div>
          </Card>

          {/* Customer CRM Card */}
          <Card className="flex flex-col gap-4">
            <h3 className="text-xs font-black text-text-main uppercase tracking-wider border-b border-border-subtle pb-3">
              👤 {tf('customerContacts', 'Customer Profile')}
            </h3>

            <div className="flex flex-col gap-3">
              <h4 className="text-sm font-bold text-text-main leading-snug">{order.customerName}</h4>

              <div className="flex flex-col gap-2.5 text-xs text-text-muted font-semibold">
                <span className="flex items-center gap-2">
                  <MdPhone className="w-4 h-4 text-color-accent-purple" /> {order.customerPhone || order.customer?.phone || 'No phone recorded'}
                  {formatWhatsAppPhone(order.customerPhone || order.customer?.phone) && (
                    <button
                      type="button"
                      onClick={async () => {
                        const phone = order.customerPhone || order.customer?.phone;
                        const existingToken = order.shareToken || order.share_token;
                        const invoiceUrl = existingToken
                          ? `${window.location.origin}/invoice/${existingToken}`
                          : await handleCreateShareLink({ silent: true, copy: false });
                        const message = buildOrderUpdateMessage({
                          customerName: order.customerName,
                          orderId: order.orderId,
                          status: order.status,
                          balanceAmount,
                          invoiceUrl,
                          language,
                        });
                        openWhatsApp(phone, message);
                      }}
                      className="ml-1.5 p-1 bg-emerald-500/10 hover:bg-emerald-500/20 border border-emerald-500/20 text-emerald-500 rounded-lg transition-all cursor-pointer flex items-center justify-center"
                      title="WhatsApp"
                      aria-label="WhatsApp"
                    >
                      <FaWhatsapp className="w-3.5 h-3.5" />
                    </button>
                  )}
                </span>

                {order.customer?.address && (
                  <div className="border-t border-border-subtle pt-2.5 mt-0.5">
                    <span className="text-[10px] uppercase font-bold tracking-wider block mb-1 text-text-muted/65">{t('address')}</span>
                    <span className="text-text-main text-xs">{order.customer.address}</span>
                  </div>
                )}
              </div>
            </div>
          </Card>
        </div>
      </div>

      {/* ── INTERNAL NOTES ── */}
      <div className="bg-bg-card border border-border-subtle rounded-2xl p-5 flex flex-col gap-4">
        <div className="flex items-center justify-between">
          <div>
            <h3 className="text-sm font-bold text-text-main">🗒️ {tf('internalNotes', 'Internal Notes')}</h3>
            <p className="text-[10px] text-text-muted mt-0.5 font-semibold">Private notes only visible to you</p>
          </div>
          <span className="text-[10px] font-bold text-text-muted bg-bg-secondary border border-border-subtle rounded-full px-2.5 py-1">
            {(() => {
              const notesArr = Array.isArray(order.notesList)
                ? order.notesList
                : (Array.isArray(order.notes) ? order.notes : []);
              return `${notesArr.length} ${notesArr.length === 1 ? 'note' : 'notes'}`;
            })()}
          </span>
        </div>

        {/* Add Note Form */}
        <form onSubmit={handleAddNote} noValidate className="flex gap-2">
          <input
            type="text"
            value={noteText}
            onChange={e => setNoteText(e.target.value)}
            placeholder="Add a note (e.g. customer wants border embroidery)..."
            maxLength={300}
            className="flex-1 bg-bg-input border border-border-subtle rounded-xl px-3 py-2 text-xs text-text-main placeholder-text-muted outline-none focus:border-color-accent-purple transition-all"
          />
          <button
            type="submit"
            disabled={noteLoading || !noteText.trim()}
            className="px-4 py-2 bg-color-accent-purple text-white-forced rounded-xl text-xs font-bold hover:bg-color-accent-purple/90 transition-all cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed shrink-0"
          >
            {noteLoading ? '...' : 'Add'}
          </button>
        </form>
        {noteError && <p className="text-xs text-rose-500 font-semibold -mt-2">{noteError}</p>}

        {/* Notes Timeline */}
        {(Array.isArray(order.notesList) ? order.notesList : (Array.isArray(order.notes) ? order.notes : [])).length > 0 ? (
          <div className="flex flex-col gap-2.5">
            {[...(Array.isArray(order.notesList) ? order.notesList : (Array.isArray(order.notes) ? order.notes : []))].reverse().map((note, idx) => {
              const rawDate = note?.addedAt || note?.createdAt;
              const dt = rawDate ? new Date(rawDate) : null;
              const formattedDate = dt && !Number.isNaN(dt.getTime())
                ? dt.toLocaleString('en-IN', { day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
                : '';
              return (
                <div key={idx} className="flex gap-3 bg-bg-secondary border border-border-subtle rounded-xl p-3">
                  <div className="w-1.5 h-1.5 rounded-full bg-color-accent-purple mt-1.5 shrink-0" />
                  <div className="flex-1 min-w-0">
                    <p className="text-xs text-text-main leading-relaxed whitespace-pre-wrap">{typeof note === 'string' ? note : note.text}</p>
                    {formattedDate && (
                      <p className="text-[10px] text-text-muted mt-1 font-semibold">
                        {formattedDate}
                      </p>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        ) : (
          <p className="text-xs text-text-muted text-center py-4 font-semibold">{tf('noNotesYet', 'No notes yet. Add the first one above.')}</p>
        )}
      </div>

      <PaymentModal
        isOpen={isPaymentModalOpen}
        onClose={() => setIsPaymentModalOpen(false)}
        balanceAmount={balanceAmount}
        payAmount={payAmount}
        setPayAmount={setPayAmount}
        payType={payType}
        setPayType={setPayType}
        paymentError={paymentError}
        setPaymentError={setPaymentError}
        paymentLoading={paymentLoading}
        onSubmit={handleRecordPayment}
        tf={tf}
      />

      <DeleteOrderModal
        isOpen={isDeleteModalOpen}
        onClose={() => setIsDeleteModalOpen(false)}
        orderId={order.orderId}
        deleteError={deleteError}
        deleteLoading={deleteLoading}
        onConfirm={handleDeleteOrder}
        tf={tf}
      />

      <AlterationModal
        isOpen={isAlterationModalOpen}
        onClose={() => setIsAlterationModalOpen(false)}
        loading={alterationLoading}
        tf={tf}
        onConfirm={async (dueDate) => {
          setAlterationLoading(true);
          try {
            await handleAlterGarment(dueDate);
          } finally {
            setAlterationLoading(false);
          }
        }}
      />
    </div>
  );
};

export default OrderDetails;
