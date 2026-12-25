import { NavLink, useNavigate } from 'react-router-dom';
import { useState } from 'react';
import { useAuth } from '../../hooks/useAuth';
import { useLanguage } from '../../context/LanguageContext';
import Modal from '../common/Modal';
import {
  MdDashboard,
  MdExitToApp,
  MdClose,
  MdPeople,
  MdAddCircle,
  MdReceipt,
  MdCheckroom,
  MdPerson,
} from 'react-icons/md';
import { GiScissors } from 'react-icons/gi';

export const Sidebar = ({ isOpen, onClose }) => {
  const { logout } = useAuth();
  const { t } = useLanguage();
  const navigate = useNavigate();
  const [logoutOpen, setLogoutOpen] = useState(false);
  const [loggingOut, setLoggingOut] = useState(false);

  const tf = (key, fallback) => {
    const val = t(key);
    return val === key ? fallback : val;
  };

  // Lean navigation matching active stitchcraft_v2 routes only
  const menuItems = [
    { name: tf('dashboard', 'Dashboard'), path: '/dashboard', icon: <MdDashboard className="w-5 h-5" /> },
    { name: tf('orders', 'Orders'), path: '/orders', icon: <MdAddCircle className="w-5 h-5" /> },
    { name: tf('garmentCatalog', 'Garment Catalog'), path: '/catalog', icon: <MdCheckroom className="w-5 h-5" /> },
    { name: tf('customerRegistry', 'Customers'), path: '/customers', icon: <MdPeople className="w-5 h-5" /> },
    { name: tf('payments', 'Payments'), path: '/payments', icon: <MdReceipt className="w-5 h-5" /> },
    { name: tf('profile', 'Profile'), path: '/profile', icon: <MdPerson className="w-5 h-5" /> },
  ];

  const handleLogout = async () => {
    if (loggingOut) return;
    setLoggingOut(true);
    try {
      await logout();
      setLogoutOpen(false);
      navigate('/login', { replace: true });
    } finally {
      setLoggingOut(false);
    }
  };

  return (
    <div className={`fixed inset-y-0 left-0 z-50 w-[260px] h-screen bg-bg-sidebar border-r border-border-subtle flex flex-col justify-between pt-8 pb-6 select-none shrink-0 transition-transform duration-300 lg:static lg:translate-x-0 overflow-hidden lg:overflow-visible print-hidden-element
      ${isOpen ? 'translate-x-0' : '-translate-x-full'}`}
    >
      <div>
        <div className="flex items-center justify-between px-6 mb-10">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-color-accent-purple flex items-center justify-center text-white">
              <GiScissors className="w-5 h-5 transform -rotate-45" />
            </div>
            <div>
              <h1 className="text-xl font-bold text-text-main tracking-wide">StitchCraft</h1>
              <span className="text-[11px] font-medium text-text-muted tracking-wide">
                {tf('tailorStudio', 'Tailor Studio')}
              </span>
            </div>
          </div>

          <button
            onClick={onClose}
            className="lg:hidden p-1.5 rounded-lg bg-bg-secondary border border-border-subtle text-text-muted hover:text-text-main cursor-pointer"
            title={tf('close', 'Close')}
          >
            <MdClose className="w-5 h-5" />
          </button>
        </div>

        <nav className="flex flex-col gap-1.5 px-3">
          {menuItems.map((item) => (
            <NavLink
              key={item.path}
              to={item.path}
              onClick={onClose}
              className={({ isActive }) =>
                `flex items-center gap-3.5 px-4 py-3 text-sm font-medium transition-colors cursor-pointer text-text-muted hover:bg-bg-hover hover:text-text-main rounded-lg
                ${isActive ? 'sidebar-active-tab' : ''}`
              }
            >
              <div className="shrink-0">{item.icon}</div>
              <span>{item.name}</span>
            </NavLink>
          ))}
        </nav>
      </div>

      <div className="px-4 flex flex-col gap-5">
        <button
          onClick={() => setLogoutOpen(true)}
          className="flex items-center justify-center gap-2 w-full py-2.5 bg-bg-secondary hover:bg-bg-card-hover text-text-main border border-border-subtle hover:border-border-strong font-medium text-sm rounded-lg transition-colors cursor-pointer"
        >
          <MdExitToApp className="w-4.5 h-4.5 text-color-accent-pink" />
          <span>{tf('logout', 'Log out')}</span>
        </button>

        <div className="text-center pb-2">
          <span className="text-[10px] font-medium text-text-muted tracking-wider opacity-60">
            © 2026 StitchCraft
          </span>
        </div>

        <Modal
          isOpen={logoutOpen}
          onClose={() => { if (!loggingOut) setLogoutOpen(false); }}
          title={tf('confirmLogout', 'Confirm logout')}
        >
          <p className="text-sm text-text-muted leading-relaxed">
            {tf('confirmLogoutDesc', 'This will end your current session on this device. Unsaved changes may be lost.')}
          </p>
          <div className="mt-6 flex gap-3">
            <button
              type="button"
              onClick={() => setLogoutOpen(false)}
              disabled={loggingOut}
              className="flex-1 py-2.5 rounded-lg border border-border-medium bg-bg-secondary text-text-main font-semibold cursor-pointer"
            >
              {tf('cancel', 'Cancel')}
            </button>
            <button
              type="button"
              onClick={handleLogout}
              disabled={loggingOut}
              className="flex-1 py-2.5 rounded-lg bg-color-accent-pink text-white-forced font-semibold disabled:opacity-60 cursor-pointer"
            >
              {loggingOut ? tf('loggingOut', 'Logging out...') : tf('logout', 'Log out')}
            </button>
          </div>
        </Modal>
      </div>
    </div>
  );
};

export default Sidebar;
