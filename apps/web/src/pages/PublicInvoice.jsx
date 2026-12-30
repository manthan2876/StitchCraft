/* src/pages/PublicInvoice.jsx */
import React, { useState, useEffect } from 'react';
import { useParams } from 'react-router-dom';
import QRCode from 'qrcode';
import { api } from '../services/api';
import { paiseToRupees, unwrapData } from '../utils/v3Formatters';
import Card from '../components/common/Card';
import { useLanguage } from '../context/LanguageContext';
import { formatCurrency, formatDate } from '../utils/formatters';
import {
  MdPrint as PrintIcon,
  MdCheckCircle as CheckIcon,
  MdReceipt as InvoiceIcon,
  MdErrorOutline,
} from 'react-icons/md';

const LocalQrCode = ({ value, className, alt = 'UPI QR Code' }) => {
  const [dataUrl, setDataUrl] = useState('');

  useEffect(() => {
    let active = true;
    if (!value) {
      setDataUrl('');
      return () => { active = false; };
    }
    QRCode.toDataURL(value, { width: 160, margin: 1 })
      .then((url) => {
        if (active) setDataUrl(url);
      })
      .catch(() => {
        if (active) setDataUrl('');
      });
    return () => { active = false; };
  }, [value]);

  if (!dataUrl) return null;
  return <img src={dataUrl} alt={alt} className={className} />;
};

export const PublicInvoice = () => {
  const { id } = useParams();
  const { t } = useLanguage();
  const [order, setOrder] = useState(null);
  const [loading, setLoading] = useState(true);
  const [isExpired, setIsExpired] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');
  const [fetchErrorKind, setFetchErrorKind] = useState('');

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  const fetchPublicInvoice = async () => {
    setLoading(true);
    setErrorMsg('');
    setFetchErrorKind('');
    setIsExpired(false);
    try {
      // Fetch from unauthenticated public guest endpoint
      const res = await api.getPublic(`/public/invoices/${id}`);
      const d = unwrapData(res);
      const items = (d?.items || []).map((item) => ({
        ...item,
        name: item.typeName || item.type || 'Garment',
        apparelType: item.typeName || item.type || 'Garment',
        quantity: 1,
        price: paiseToRupees(Number(item.pricePaise || 0) + Number(item.liningPaise || 0)),
      }));
      const totalAmount = paiseToRupees(d?.totalPaise);
      const paidAmount = paiseToRupees(Number(d?.paidPaise || 0));
      setOrder({
        ...d,
        orderId: d?.invoiceNumber,
        date: d?.issuedOn,
        deliveryDate: items[0]?.dueDate || d?.issuedOn,
        customerName: d?.customer?.name || 'Customer',
        apparelType: items[0]?.apparelType || 'Garment',
        price: totalAmount,
        items,
        payment: {
          totalAmount,
          paidAmount,
          balanceAmount: paiseToRupees(d?.balancePaise),
        },
      });
    } catch (err) {
        console.error('Failed to load guest invoice details:', err);
        const msg = err.response?.data?.message || err.message || '';
        const status = err.status ?? err.response?.status;
        if (
          status === 410 ||
          msg.toLowerCase().includes('expired') ||
          msg.toLowerCase().includes('revoked')
        ) {
          setIsExpired(true);
          setFetchErrorKind('expired');
        } else if (status === 404 || msg.toLowerCase().includes('not found')) {
          setFetchErrorKind('not-found');
        } else if (!navigator.onLine || status === 0 || err.name === 'TypeError') {
          setFetchErrorKind('network');
        }
        setErrorMsg(msg);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    const referrerMeta = document.createElement('meta');
    referrerMeta.name = 'referrer';
    referrerMeta.content = 'no-referrer';
    const robotsMeta = document.createElement('meta');
    robotsMeta.name = 'robots';
    robotsMeta.content = 'noindex, nofollow';
    document.head.appendChild(referrerMeta);
    document.head.appendChild(robotsMeta);
    return () => {
      document.head.removeChild(referrerMeta);
      document.head.removeChild(robotsMeta);
    };
  }, []);

  useEffect(() => {
    fetchPublicInvoice();
  }, [id]);

  if (loading) {
    return (
      <div className="w-screen h-screen flex flex-col items-center justify-center bg-bg-primary gap-4 text-xs font-semibold text-text-muted">
        <div className="w-10 h-10 rounded-full border-4 border-color-accent-purple border-t-transparent animate-spin"></div>
        <span>{tf('loadingInvoice', 'Loading invoice...')}</span>
      </div>
    );
  }

  if (isExpired) {
    return (
      <div className="w-screen h-screen flex items-center justify-center bg-bg-primary p-4">
        <Card className="flex flex-col items-center justify-center py-10 px-6 text-center gap-4 max-w-md w-full border border-border-subtle shadow-theme-md">
          <div className="w-14 h-14 rounded-full bg-color-accent-pink/15 text-color-accent-pink flex items-center justify-center">
            <MdErrorOutline className="w-8 h-8" />
          </div>
          <h4 className="text-lg font-bold text-text-main">{tf('invoiceExpiredTitle', 'Invoice Link Expired or Revoked')}</h4>
          <p className="text-xs text-text-muted leading-relaxed max-w-sm">
            {tf('invoiceExpiredDesc', 'For customer privacy and security, guest invoice links expire automatically or when renewed by the tailor shop. Please contact the boutique to request a refreshed link.')}
          </p>
        </Card>
      </div>
    );
  }

  if (!order) {
    return (
      <div className="w-screen h-screen flex items-center justify-center bg-bg-primary p-4">
        <Card className="flex flex-col items-center justify-center py-12 text-center gap-4 max-w-sm w-full">
          <InvoiceIcon className="w-12 h-12 text-text-muted opacity-50" />
          <h4 className="text-base font-bold text-text-main">
            {fetchErrorKind === 'network' ? 'Network connection issue' : fetchErrorKind === 'not-found' ? 'Invoice Not Found' : 'Unable to load invoice'}
          </h4>
          <p className="text-xs text-text-muted font-medium">
            {fetchErrorKind === 'network'
              ? 'The invoice could not be reached. Check your connection and retry.'
              : fetchErrorKind === 'not-found'
                ? 'This shared link does not match an available invoice.'
                : (errorMsg || 'Please retry loading this shared invoice.')}
          </p>
          {fetchErrorKind !== 'not-found' && (
            <button
              type="button"
              onClick={fetchPublicInvoice}
              className="px-4 py-2 rounded-xl border border-border-medium bg-bg-secondary text-text-main text-xs font-bold"
            >
              Retry
            </button>
          )}
        </Card>
      </div>
    );
  }

  // Calculations
  const liningTotal = order.needsAster ? (order.asterQuantity * order.asterSellingPrice) : 0;
  const billTotal = order.price + liningTotal;
  const paidAmount = order.payment?.paidAmount || 0;
  const balanceDue = Math.max(0, billTotal - paidAmount);

  const upiVpa = typeof order.shop?.upiId === 'string' && /^[^\s@]+@[^\s@]+$/.test(order.shop.upiId.trim())
    ? order.shop.upiId.trim()
    : '';
  const upiPaymentUri = upiVpa
    ? `upi://pay?pa=${encodeURIComponent(upiVpa)}&pn=${encodeURIComponent(order.shop?.shopName || 'StitchCraft')}&am=${balanceDue.toFixed(2)}&cu=INR&tn=${encodeURIComponent(`Invoice-${order.orderId}`)}`
    : '';
  const invoiceCode = `${order.shop?.invoicePrefix || 'INV'}-${order.orderId}`;

  let billingStatus = 'Unpaid';
  if (paidAmount > 0) {
    billingStatus = balanceDue === 0 ? 'Paid' : 'Partial';
  }

  const getStatusBadgeClass = (status) => {
    switch (status) {
      case 'Paid':
        return 'bg-emerald-500/10 text-emerald-500 border border-emerald-500/20';
      case 'Partial':
        return 'bg-amber-500/10 text-amber-500 border border-amber-500/20';
      case 'Unpaid':
        return 'bg-rose-500/10 text-rose-500 border border-rose-500/20';
      default:
        return 'bg-bg-hover text-text-muted border border-border-subtle';
    }
  };

  const handlePrint = () => {
    window.print();
  };

  return (
    <div className="w-screen min-h-screen bg-bg-primary p-4 sm:p-8 select-none text-left">
      <style dangerouslySetInnerHTML={{
        __html: `
        @media print {
          /* Hide sidebar, topbar, buttons, back links, and other non-print elements */
          .print-hidden-element, button, a {
            display: none !important;
          }
          
          /* Reset root layout structural limits to let content flow naturally on paper */
          html, body, #root, #root > div, main {
            height: auto !important;
            min-height: 0 !important;
            overflow: visible !important;
            position: static !important;
            background: white !important;
            color: black !important;
            width: 100% !important;
            margin: 0 !important;
            padding: 0 !important;
          }
          
          /* Style the printable invoice card container specifically for paper output */
          #printable-invoice {
            visibility: visible !important;
            display: flex !important;
            flex-direction: column !important;
            background: white !important;
            color: black !important;
            border: none !important;
            box-shadow: none !important;
            margin: 0 !important;
            padding: 2cm !important;
            width: 100% !important;
            max-width: 100% !important;
            position: static !important;
          }
          
          /* Ensure all text inside invoice displays properly */
          #printable-invoice * {
            visibility: visible !important;
            color: black !important;
          }
        }
      `}} />

      <div className="max-w-4xl mx-auto flex flex-col gap-6">
        {/* Print controls (hidden on print) */}
        <div className="flex justify-end print-hidden-element">
          <button
            onClick={handlePrint}
            className="px-4 py-2 bg-bg-secondary hover:bg-bg-card-hover text-text-main border border-border-medium hover:border-color-accent-purple/50 font-bold rounded-xl shadow-lg text-xs cursor-pointer flex items-center gap-1.5 transition-all"
          >
            <PrintIcon className="w-4 h-4 text-color-accent-purple" />
            <span>{tf('printInvoice', 'Print / Save Invoice')}</span>
          </button>
        </div>

        {/* Printable Invoice Container */}
        <Card id="printable-invoice" className="flex flex-col gap-8 p-8 sm:p-12 bg-bg-secondary border border-border-subtle shadow-card rounded-[24px]">
          {/* Invoice Header */}
          <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-6 border-b border-border-subtle pb-6">
            <div className="flex items-center gap-3">
              {order.shop?.logoUrl ? (
                <img
                  src={order.shop.logoUrl}
                  alt={order.shop?.shopName || 'Shop Logo'}
                  className="w-12 h-12 rounded-xl object-cover border border-border-subtle shadow-sm bg-white"
                />
              ) : (
                <div className="w-12 h-12 rounded-xl bg-color-accent-purple flex items-center justify-center text-white-forced shadow-sm">
                  <InvoiceIcon className="w-7 h-7 text-white-forced" />
                </div>
              )}
              <div>
                <h1 className="text-2xl font-black text-text-main tracking-wider">{order.shop?.shopName || 'StitchCraft'}</h1>
                <p className="text-[10px] font-bold text-text-muted uppercase tracking-widest mt-0.5">
                  {order.shop?.phone ? `${order.shop.phone}${order.shop.address ? ' • ' + order.shop.address : ''}` : 'Tailor Shop Invoice'}
                </p>
                {order.shop?.gstin && (
                  <p className="text-[9px] font-semibold text-color-accent-purple mt-0.5">
                    GSTIN: {order.shop.gstin}
                  </p>
                )}
              </div>
            </div>

            <div className="text-left sm:text-right">
              <h2 className="text-lg font-black text-color-accent-purple tracking-wide">{tf('invoiceTitle', 'INVOICE')}</h2>
              <div className="flex flex-col gap-0.5 mt-1.5 text-xs text-text-muted font-bold">
                <span>{tf('invoiceid', 'Invoice ID')}: <strong className="text-text-main font-black">{invoiceCode}</strong></span>
                <span>{tf('orderRef', 'Order Ref')}: <strong className="text-text-main">{order.orderId}</strong></span>
                <span>{tf('billingDate', 'Billing Date')}: <strong>{formatDate(order.date)}</strong></span>
                <span>{tf('dueDate', 'Due Date')}: <strong>{formatDate(order.deliveryDate)}</strong></span>
              </div>
            </div>
          </div>

          {/* Customer & Merchant Profiles */}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-8 border-b border-border-subtle pb-6 text-xs text-text-muted">
            <div className="flex flex-col gap-2">
              <span className="text-[9px] font-extrabold uppercase tracking-widest text-text-muted/60">{tf('billedTo', 'Billed To')}</span>
              <div className="flex flex-col gap-1 text-sm font-semibold text-text-main">
                <span className="font-extrabold text-base text-color-accent-purple">{order.customerName}</span>
                <span className="text-xs text-text-muted">{tf('verifiedInvoice', 'Verified Tailor Receipt')}</span>
              </div>
            </div>

            <div className="flex flex-col gap-2 sm:items-end sm:text-right">
              <span className="text-[9px] font-extrabold uppercase tracking-widest text-text-muted/60">{tf('merchantDetails', 'Merchant Details')}</span>
              <div className="flex flex-col gap-1 text-sm font-semibold text-text-main">
                <span className="font-extrabold text-base text-text-main">{order.shop?.shopName || 'StitchCraft Tailors'}</span>
                <span>{order.shop?.address || 'Boutique Tailoring Studio'}</span>
                {order.shop?.phone && <span>{tf('phone', 'Phone')}: {order.shop.phone}</span>}
                {upiVpa && <span className="text-xs font-mono text-text-muted">UPI: {upiVpa}</span>}
                {order.shop?.gstin && <span className="text-xs font-mono text-text-muted">GST: {order.shop.gstin}</span>}
              </div>
            </div>
          </div>

          {/* Line Items Table */}
          <div className="flex flex-col gap-3">
            <span className="text-[9px] font-extrabold uppercase tracking-widest text-text-muted/60">{tf('invoiceLineItems', 'Invoice Line Items')}</span>
            <div className="overflow-hidden border border-border-subtle rounded-xl bg-bg-primary/20">
              <table className="w-full border-collapse text-left text-xs">
                <thead>
                  <tr className="bg-bg-secondary border-b border-border-subtle text-[10px] font-extrabold text-text-muted uppercase tracking-wider">
                    <th className="px-4 py-3">{tf('itemDesc', 'Item Description')}</th>
                    <th className="px-4 py-3 text-center">{tf('quantity', 'Quantity')}</th>
                    <th className="px-4 py-3 text-right">{tf('unitPrice', 'Unit Price')}</th>
                    <th className="px-4 py-3 text-right">{tf('amount', 'Amount')}</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border-subtle font-semibold text-text-main">
                  {/* Stitching Service Items */}
                  {order.items && order.items.length > 0 ? (
                    order.items.map((item, idx) => (
                      <tr key={item.id || idx}>
                        <td className="px-4 py-4.5">
                          <span className="font-bold block text-sm">{item.name || item.apparelType} {tf('stitchingService', 'Stitching Service')}</span>
                          <span className="text-[10px] text-text-muted font-normal mt-0.5 block">
                            {item.fabric ? `Fabric: ${item.fabric}` : tf('stitchingServiceDesc', 'Custom tailoring package')}
                          </span>
                        </td>
                        <td className="px-4 py-4.5 text-center">{item.quantity || 1}</td>
                        <td className="px-4 py-4.5 text-right">{formatCurrency(item.price)}</td>
                        <td className="px-4 py-4.5 text-right font-bold">{formatCurrency((item.price || 0) * (item.quantity || 1))}</td>
                      </tr>
                    ))
                  ) : (
                    <tr>
                      <td className="px-4 py-4.5">
                        <span className="font-bold block text-sm">{order.apparelType} {tf('stitchingService', 'Stitching Service')}</span>
                        <span className="text-[10px] text-text-muted font-normal mt-0.5 block">{tf('stitchingServiceDesc', 'Custom tailoring stitching service package')}</span>
                      </td>
                      <td className="px-4 py-4.5 text-center">1</td>
                      <td className="px-4 py-4.5 text-right">{formatCurrency(order.price)}</td>
                      <td className="px-4 py-4.5 text-right font-bold">{formatCurrency(order.price)}</td>
                    </tr>
                  )}

                  {/* Lining Material Item (if needsAster is true) */}
                  {order.needsAster && (
                    <tr>
                      <td className="px-4 py-4.5">
                        <span className="font-bold block text-sm">{tf('liningMaterial', 'Lining / Astar Material')}: {order.asterInventoryItem?.itemName || 'Lining Material'}</span>
                        <span className="text-[10px] text-text-muted font-normal mt-0.5 block">Material used for inner garment lining support</span>
                      </td>
                      <td className="px-4 py-4.5 text-center">{order.asterQuantity} {order.asterInventoryItem?.unit || 'meters'}</td>
                      <td className="px-4 py-4.5 text-right">{formatCurrency(order.asterSellingPrice)}</td>
                      <td className="px-4 py-4.5 text-right font-bold">{formatCurrency(liningTotal)}</td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>

          {/* Financial Summary */}
          <div className="flex flex-col sm:flex-row justify-between items-start gap-6 pt-4">
            <div className="flex flex-col gap-2">
              <span className="text-[9px] font-extrabold uppercase tracking-widest text-text-muted/60">{tf('invoiceStatus', 'Invoice Status')}</span>
              <div className="flex items-center gap-2">
                <span className={`px-3 py-1 rounded-lg text-xs font-black uppercase tracking-wider ${getStatusBadgeClass(billingStatus)}`}>
                  {tf(billingStatus.toLowerCase(), billingStatus)}
                </span>
                {billingStatus === 'Paid' && <CheckIcon className="w-5 h-5 text-emerald-500" />}
              </div>

              {balanceDue > 0 && upiPaymentUri && (
                <div className="mt-3 p-3 bg-bg-primary/50 border border-border-subtle rounded-xl flex items-center gap-3">
                  <LocalQrCode
                    value={upiPaymentUri}
                    alt="UPI QR Code"
                    className="w-16 h-16 rounded-lg border border-border-medium bg-white p-1"
                  />
                  <div className="flex flex-col gap-1 text-left">
                    <span className="text-[10px] font-bold text-text-main">{tf('payViaUpi', 'Pay Balance via UPI')}</span>
                    <span className="text-[9px] text-text-muted">UPI ID: <strong className="font-mono text-text-main">{upiVpa}</strong></span>
                    <a
                      href={upiPaymentUri}
                      className="inline-flex items-center text-[10px] font-bold text-color-accent-purple hover:underline"
                    >
                      {tf('openUpiApp', 'Open UPI App')} ↗
                    </a>
                  </div>
                </div>
              )}

              <p className="text-[10px] text-text-muted max-w-xs mt-1 leading-relaxed">
                {(tf('secureElectronicInvoice', 'This is a secure electronic copy of your tailoring invoice at {shopName}. Thank you for your business.'))
                  .replace('{shopName}', order.shop?.shopName || 'StitchCraft')}
              </p>
            </div>

            <div className="w-full sm:w-[280px] flex flex-col gap-3 text-xs text-text-muted">
              <div className="flex justify-between font-bold">
                <span>{tf('subtotal', 'Subtotal')}</span>
                <span className="text-text-main font-semibold">{formatCurrency(billTotal)}</span>
              </div>
              <div className="flex justify-between font-bold">
                <span>{tf('salesTax', 'Sales Tax (0%)')}</span>
                <span className="text-text-main font-semibold">{formatCurrency(0)}</span>
              </div>
              <div className="flex justify-between border-t border-border-subtle pt-2.5 font-bold">
                <span>{tf('totalBill', 'Total Bill')}</span>
                <span className="text-text-main font-semibold">{formatCurrency(billTotal)}</span>
              </div>
              <div className="flex justify-between font-bold">
                <span>{tf('totalPaid', 'Total Paid')}</span>
                <span className="text-emerald-500 font-bold">{formatCurrency(paidAmount)}</span>
              </div>
              <div className="flex justify-between border-t border-border-strong border-double pt-2.5 text-sm font-black">
                <span className="text-text-main uppercase tracking-wider">{tf('balanceDue', 'Balance Due')}</span>
                <span className="text-rose-500">{formatCurrency(balanceDue)}</span>
              </div>
            </div>
          </div>
        </Card>
      </div>
    </div>
  );
};

export default PublicInvoice;
