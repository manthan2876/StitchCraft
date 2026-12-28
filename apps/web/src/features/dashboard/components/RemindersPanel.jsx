/* src/features/dashboard/components/RemindersPanel.jsx */
import { Link } from 'react-router-dom';
import { MdNotificationsActive, MdArrowForward } from 'react-icons/md';
import Card from '../../../components/common/Card';
import { formatDate } from '../../../utils/formatters';

export const RemindersPanel = ({
  reminders = [],
  t,
}) => {
  return (
    <Card className="flex flex-col gap-4">
      <div className="flex items-center justify-between border-b border-border-subtle pb-3">
        <div>
          <h3 className="text-base font-bold text-text-main tracking-wide">{t('todayReminders')}</h3>
          <p className="text-xs text-text-muted mt-0.5">{t('todayRemindersSub')}</p>
        </div>
        <MdNotificationsActive className="w-5 h-5 text-color-accent-pink" />
      </div>

      <div className="flex flex-col gap-3">
        {reminders.length === 0 ? (
          <div className="text-xs text-text-muted text-center py-6">
            {t('noReminders')}
          </div>
        ) : (
          reminders.map((alert) => {
            const label = alert.message || `${alert.garment_type || 'Garment'} ${alert.tag_no ? `#${alert.tag_no}` : ''}`.trim();
            const dueDate = alert.createdAt || alert.due_date;
            const dotColor = alert.isLate
              ? 'bg-color-accent-pink'
              : alert.isToday
                ? 'bg-color-accent-blue'
                : 'bg-color-accent-amber';
            const content = (
              <div className="p-3 bg-bg-secondary border border-border-subtle rounded-xl flex items-start gap-3 hover:border-border-medium transition-colors">
                <div className={`w-2 h-2 rounded-full ${dotColor} shrink-0 mt-1.5`} />
                <div className="flex-1 min-w-0">
                  <p className="text-xs text-text-main font-semibold leading-relaxed text-left">
                    {label}
                  </p>
                  {dueDate && (
                    <span className="text-[10px] text-text-muted font-bold block mt-1 uppercase tracking-wider">
                      {formatDate(dueDate)}
                    </span>
                  )}
                </div>
              </div>
            );

            return alert.orderId ? (
              <Link key={alert._id || alert.id} to={`/orders/${alert.orderId}`} className="block">
                {content}
              </Link>
            ) : (
              <div key={alert._id || alert.id}>{content}</div>
            );
          })
        )}
      </div>

      <Link
        to="/orders"
        className="mt-2 text-xs font-bold text-color-accent-purple hover:underline flex items-center justify-center gap-1"
      >
        <span>{t('orders')}</span>
        <MdArrowForward className="w-3.5 h-3.5" />
      </Link>
    </Card>
  );
};

export default RemindersPanel;
