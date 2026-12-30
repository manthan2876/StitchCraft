/**
 * Date/time helpers pinned to India Standard Time (Asia/Kolkata).
 * Avoids UTC midnight bugs where "today" is yesterday before 5:30 AM IST.
 */
export const todayIsoInIst = (date = new Date()) => (
  date.toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' })
);

export const calculateOrderTotalPaise = (garments = []) => (
  (garments || []).reduce((sum, g) => {
    if (!g || g.deleted_at || g.status === 'cancelled') return sum;
    return sum + Math.max(0, Number(g.pricePaise ?? g.price_paise ?? 0))
      + Math.max(0, Number(g.liningPaise ?? g.lining_paise ?? 0));
  }, 0)
);
