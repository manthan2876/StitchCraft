import React, { useState, useEffect } from 'react';
import { Navigate, Outlet, useLocation, useNavigate } from 'react-router-dom';
import { MdAdd, MdPersonAdd, MdStraighten } from 'react-icons/md';
import { GiSewingNeedle } from 'react-icons/gi';
import { useAuth } from '../../hooks/useAuth';
import { useLanguage } from '../../context/LanguageContext';
import Sidebar from './Sidebar';
import Topbar from './Topbar';

export const AppLayout = () => {
  const { user, loading } = useAuth();
  const { t } = useLanguage();
  const location = useLocation();
  const navigate = useNavigate();
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const [fabOpen, setFabOpen] = useState(false);

  useEffect(() => {
    setFabOpen(false);
  }, [location.pathname]);

  if (loading) {
    return (
      <div className="w-screen h-screen flex flex-col items-center justify-center bg-bg-primary gap-4">
        <div className="w-12 h-12 rounded-full border-4 border-color-accent-purple border-t-transparent animate-spin"></div>
        <span className="text-sm font-semibold text-text-muted">Unlocking Ledger...</span>
      </div>
    );
  }

  if (!user) {
    return <Navigate to="/login" state={{ from: location }} replace />;
  }

  const getPageTitle = () => {
    if (location.pathname === '/dashboard') return t('dashboard');
    if (location.pathname === '/profile') return t('profile');
    if (location.pathname === '/customers') return t('customerRegistry');
    if (location.pathname.startsWith('/customers/')) return t('customerDetails');
    if (location.pathname === '/orders') return t('ordersRegistry');
    if (location.pathname === '/new-order') return t('newOrder');
    if (location.pathname.includes('/edit') && location.pathname.includes('/orders/')) return t('editOrder');
    if (location.pathname.startsWith('/orders/')) return t('orderDetails');
    if (location.pathname === '/payments') return t('paymentsLedger');
    if (location.pathname === '/catalog') return t('garmentCatalog');
    return 'StitchCraft';
  };

  return (
    <div className="flex h-screen w-screen overflow-hidden bg-bg-primary relative">
      {sidebarOpen && (
        <div
          className="fixed inset-0 bg-black/60 backdrop-blur-xs z-40 lg:hidden"
          onClick={() => setSidebarOpen(false)}
        />
      )}

      <Sidebar isOpen={sidebarOpen} onClose={() => setSidebarOpen(false)} />

      <div className="flex flex-col flex-1 overflow-hidden">
        <Topbar pageTitle={getPageTitle()} onMenuToggle={() => setSidebarOpen(prev => !prev)} />

        <main className="flex-1 overflow-y-auto p-4 sm:p-8 pb-24 sm:pb-24 bg-bg-primary">
          <Outlet />
        </main>
      </div>

      {/* Global Floating Action Button */}
      <div className="fixed bottom-6 right-6 z-50 flex flex-col items-end gap-3">
        <div
          className={`flex flex-col gap-2 items-end transition-all duration-300 ${
            fabOpen
              ? 'opacity-100 translate-y-0 pointer-events-auto'
              : 'opacity-0 translate-y-4 pointer-events-none'
          }`}
        >
          {[
            { label: t('createOrder'), icon: <GiSewingNeedle className="w-4 h-4" />, to: '/new-order', color: 'bg-color-accent-purple' },
            { label: t('newCustomer'), icon: <MdPersonAdd className="w-4 h-4" />, to: '/customers?action=new', color: 'bg-color-accent-blue' },
            { label: t('addMeasurement'), icon: <MdStraighten className="w-4 h-4" />, to: '/customers', color: 'bg-color-accent-pink' },
          ].map((action) => (
            <button
              key={action.label}
              type="button"
              onClick={() => {
                setFabOpen(false);
                navigate(action.to);
              }}
              className={`flex items-center gap-3 px-4 py-2.5 ${action.color} text-white-forced rounded-2xl font-bold text-sm shadow-xl cursor-pointer hover:opacity-90 active:scale-95 transition-all whitespace-nowrap`}
            >
              {action.icon}
              <span>{action.label}</span>
            </button>
          ))}
        </div>

        <button
          type="button"
          aria-label={fabOpen ? t('close') : t('newOrder')}
          aria-expanded={fabOpen}
          onClick={() => setFabOpen((prev) => !prev)}
          className={`w-14 h-14 rounded-2xl flex items-center justify-center shadow-2xl cursor-pointer transition-all duration-300 ${
            fabOpen
              ? 'bg-rose-500 shadow-rose-500/30 rotate-45'
              : 'bg-color-accent-purple shadow-color-accent-purple/40 hover:scale-110 active:scale-95'
          }`}
        >
          <MdAdd className="w-7 h-7 text-white-forced" />
        </button>
      </div>

      {fabOpen && (
        <div
          className="fixed inset-0 z-40"
          onClick={() => setFabOpen(false)}
        />
      )}
    </div>
  );
};

export default AppLayout;
