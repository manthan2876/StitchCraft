/* src/pages/Dashboard.jsx */
import StatCard from '../components/specific/StatCard';
import RecentOrders from '../components/specific/RecentOrders';
import Card from '../components/common/Card';
import { GiScissors } from 'react-icons/gi';
import {
  MdTimer, MdWarning, MdPeople, MdNotificationsActive
} from 'react-icons/md';

// Custom State/Business Logic Hook
import useDashboard from '../features/dashboard/hooks/useDashboard';

// Modular Feature Components
import WeeklyStitchingChart from '../features/dashboard/components/WeeklyStitchingChart';
import DashboardCalendar from '../features/dashboard/components/DashboardCalendar';
import RemindersPanel from '../features/dashboard/components/RemindersPanel';

export const Dashboard = () => {
  const {
    navigate,
    t,
    settings,
    stats,
    loading,
    activeDayIdx,
    setActiveDayIdx,
    selectedRange,
    setSelectedRange,
    calendarMonth,
    calendarYear,
    updateOrderStatus,
    handlePrevMonth,
    handleNextMonth,
    handlePrevYear,
    handleNextYear,
    handleDayClick,
    filteredOrders,
  } = useDashboard();

  return (
    <div className="flex flex-col gap-6 select-none">
      {settings.showStatsCards && (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6">
          <StatCard
            title={t('todayDelivery')}
            value={loading ? '—' : stats.todayDelivery}
            subtitle={t('todayDeliverySub')}
            variant="blue"
            icon={<MdTimer className="w-6 h-6 text-white-forced" />}
            onClick={() => navigate('/orders?due=today')}
          />
          <StatCard
            title={t('lateDelivery')}
            value={loading ? '—' : stats.lateDelivery}
            subtitle={t('lateDeliverySub')}
            variant="pink"
            icon={<MdWarning className="w-6 h-6 text-white-forced animate-bounce" />}
            onClick={() => navigate('/orders?due=late')}
          />
          <StatCard
            title={t('incomingOrdersCount')}
            value={loading ? '—' : stats.incomingOrders}
            subtitle={t('incomingOrdersSub')}
            variant="purple"
            icon={<GiScissors className="w-6 h-6 text-white-forced" />}
            onClick={() => navigate('/orders?created=today')}
          />
          <StatCard
            title={t('totalCustomers')}
            value={loading ? '—' : stats.totalCustomers}
            subtitle={t('totalCustomersSub')}
            variant="emerald"
            icon={<MdPeople className="w-6 h-6 text-white-forced" />}
            onClick={() => navigate('/customers')}
          />
        </div>
      )}

      {(() => {
        const showLeftCol = settings.showRecentOrders || settings.showWeeklyStitching;
        const showRightCol = settings.showCalendar || settings.showReminders;

        if (!showLeftCol && !showRightCol) {
          return (
            <Card className="flex flex-col items-center justify-center py-20 text-center">
              <div className="w-16 h-16 rounded-2xl bg-bg-secondary border border-border-subtle flex items-center justify-center text-text-muted mb-4 shadow-inner">
                <MdNotificationsActive className="w-8 h-8 text-color-accent-purple" />
              </div>
              <h3 className="text-lg font-bold text-text-main">{tf('dashboardEmpty', 'Dashboard is Empty')}</h3>
              <p className="text-xs text-text-muted max-w-sm mt-1 mb-6 font-semibold">
                All widgets are hidden. Go to Settings to select the graphs and data cards you want to see.
              </p>
              <button
                onClick={() => navigate('/profile')}
                className="px-6 py-2.5 bg-color-accent-purple text-white-forced rounded-xl font-bold text-xs shadow-lg shadow-color-accent-purple/20 hover:opacity-90 active:scale-95 transition-all cursor-pointer"
              >
                Go to Settings
              </button>
            </Card>
          );
        }

        return (
          <div className={`grid grid-cols-1 ${showLeftCol && showRightCol ? 'lg:grid-cols-3' : ''} gap-8`}>
            {showLeftCol && (
              <div className={`${showLeftCol && showRightCol ? 'lg:col-span-2' : 'w-full'} flex flex-col gap-6 text-left`}>
                {settings.showRecentOrders && (
                  <RecentOrders
                    orders={filteredOrders}
                    onUpdateStatus={updateOrderStatus}
                    onEditOrder={(order) => navigate(`/orders/${order._id}/edit`)}
                  />
                )}

                {settings.showWeeklyStitching && (
                  <WeeklyStitchingChart
                    chartData={stats.dailyStitching}
                    incomeData={stats.dailyIncome}
                    dayLabels={stats.dailyStitchingLabels}
                    activeDayIdx={activeDayIdx}
                    setActiveDayIdx={setActiveDayIdx}
                    t={t}
                  />
                )}
              </div>
            )}

            {showRightCol && (
              <div className={`${showLeftCol && showRightCol ? 'lg:col-span-1' : 'w-full'} flex flex-col gap-6 text-left`}>
                {settings.showCalendar && (
                  <DashboardCalendar
                    calendarMonth={calendarMonth}
                    calendarYear={calendarYear}
                    handlePrevMonth={handlePrevMonth}
                    handleNextMonth={handleNextMonth}
                    handlePrevYear={handlePrevYear}
                    handleNextYear={handleNextYear}
                    selectedRange={selectedRange}
                    setSelectedRange={setSelectedRange}
                    handleDayClick={handleDayClick}
                    filteredOrdersCount={filteredOrders.length}
                    t={t}
                  />
                )}

                {settings.showReminders && (
                  <RemindersPanel
                    reminders={stats.reminders}
                    t={t}
                  />
                )}
              </div>
            )}
          </div>
        );
      })()}
    </div>
  );
};

export default Dashboard;
