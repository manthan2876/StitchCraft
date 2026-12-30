/* src/features/profile/components/ShopInfoTab.jsx */
import Card from '../../../components/common/Card';
import { MdStorefront, MdCheck } from 'react-icons/md';

/**
 * Pure v3 single-shop summary card (one shop per owner account).
 */
export const ShopInfoTab = ({ user, t }) => {
  const shop = user?.shop || {};
  return (
    <div className="flex flex-col gap-6">
      <Card className="flex flex-col gap-5">
        <div className="flex items-center justify-between border-b border-border-subtle pb-4">
          <div>
            <h3 className="text-base font-bold text-text-main">{t('shopInfo') === 'shopInfo' ? 'Shop Info' : t('shopInfo')}</h3>
            <p className="text-xs text-text-muted mt-0.5">Each account manages one shop in StitchCraft v3.</p>
          </div>
          <span className="px-2.5 py-1 text-[10px] font-black uppercase tracking-wider bg-color-accent-purple/15 text-color-accent-purple rounded-lg flex items-center gap-1">
            <MdCheck className="w-3.5 h-3.5" />
            <span>Active</span>
          </span>
        </div>

        <div className="flex items-start gap-3 text-left">
          <div className="w-11 h-11 rounded-xl bg-color-accent-purple/15 text-color-accent-purple flex items-center justify-center shrink-0">
            <MdStorefront className="w-6 h-6" />
          </div>
          <div className="flex flex-col gap-1.5 text-sm text-text-muted">
            <h4 className="text-base font-bold text-text-main">{shop.name || user?.shopName || 'My Shop'}</h4>
            {shop.owner_name && <span>Owner: {shop.owner_name}</span>}
            {shop.phone && <span>Phone: {shop.phone}</span>}
            {shop.address && <span>Address: {shop.address}</span>}
            {shop.upi_id && <span className="font-mono text-xs text-color-accent-purple">UPI: {shop.upi_id}</span>}
            <span>Daily capacity: {shop.daily_capacity ?? 3} garments/day</span>
          </div>
        </div>
      </Card>
    </div>
  );
};

export default ShopInfoTab;
