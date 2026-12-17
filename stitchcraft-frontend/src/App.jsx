import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom';
import { ThemeProvider } from './context/ThemeContext';
import { LanguageProvider } from './context/LanguageContext';
import { AuthProvider } from './context/AuthContext';
import AppLayout from './components/layout/AppLayout';
import Login from './pages/Login';
import Signup from './pages/Signup';
import ForgotPassword from './pages/ForgotPassword';
import ResetPassword from './pages/ResetPassword';
import Dashboard from './pages/Dashboard';
import Profile from './pages/Profile';
import Customers from './pages/Customers';
import CustomerDetails from './pages/CustomerDetails';
import Orders from './pages/Orders';
import OrderDetails from './pages/OrderDetails';
import NewOrder from './pages/NewOrder';
import EditOrder from './pages/EditOrder';
import Payments from './pages/Payments';
import Ledger from './pages/Ledger';
import Delivery from './pages/Delivery';
import Notifications from './pages/Notifications';
import Karigars from './pages/Karigars';
import KarigarDetails from './pages/KarigarDetails';
import Inventory from './pages/Inventory';
import Invoices from './pages/Invoices';
import InvoiceDetails from './pages/InvoiceDetails';
import PublicInvoice from './pages/PublicInvoice';
import StaffManagement from './pages/StaffManagement';
import NotFound from './pages/NotFound';
import { useAuth } from './hooks/useAuth';
import { canAccessPath, normalizeRole } from './config/roleNavigation';

const RoleGuard = ({ children }) => {
  const { user } = useAuth();
  const role = normalizeRole(user?.role);

  if (!canAccessPath(role, window.location.pathname)) {
    return (
      <div className="w-full min-h-[60vh] flex items-center justify-center p-6">
        <div className="max-w-md w-full rounded-2xl border border-border-medium bg-bg-secondary p-8 text-center">
          <h1 className="text-xl font-bold text-text-main">Not available for your role</h1>
          <p className="mt-2 text-sm text-text-muted">
            This area is restricted for {role || 'your current'} accounts. Return to a page available to you.
          </p>
          <button
            type="button"
            onClick={() => { window.location.href = '/dashboard'; }}
            className="mt-6 px-5 py-2.5 rounded-xl bg-color-accent-purple text-white font-bold"
          >
            Return to dashboard
          </button>
        </div>
      </div>
    );
  }

  return children;
};

export const App = () => {
  return (
    <ThemeProvider>
      <LanguageProvider>
        <AuthProvider>
          <BrowserRouter>
            <Routes>
              {/* Public Authentication Routes */}
              <Route path="/login" element={<Login />} />
              <Route path="/signup" element={<Signup />} />
              <Route path="/forgot-password" element={<ForgotPassword />} />
              <Route path="/reset-password" element={<ResetPassword />} />
              
              {/* Customer Guest Invoice Route */}
              <Route path="/invoice/share/:id" element={<PublicInvoice />} />

              {/* Authenticated Application Shell */}
              <Route element={<AppLayout />}>
                <Route path="/dashboard" element={<RoleGuard><Dashboard /></RoleGuard>} />
                <Route path="/profile" element={<RoleGuard><Profile /></RoleGuard>} />
                <Route path="/customers" element={<RoleGuard><Customers /></RoleGuard>} />
                <Route path="/customers/:id" element={<RoleGuard><CustomerDetails /></RoleGuard>} />
                <Route path="/orders" element={<RoleGuard><Orders /></RoleGuard>} />
                <Route path="/orders/:id" element={<RoleGuard><OrderDetails /></RoleGuard>} />
                <Route path="/new-order" element={<RoleGuard><NewOrder /></RoleGuard>} />
                <Route path="/orders/:id/edit" element={<RoleGuard><EditOrder /></RoleGuard>} />
                <Route path="/invoices" element={<RoleGuard><Invoices /></RoleGuard>} />
                <Route path="/invoices/:id" element={<RoleGuard><InvoiceDetails /></RoleGuard>} />
                <Route path="/payments" element={<RoleGuard><Payments /></RoleGuard>} />
                <Route path="/ledger" element={<RoleGuard><Ledger /></RoleGuard>} />
                <Route path="/deliveries" element={<RoleGuard><Delivery /></RoleGuard>} />
                <Route path="/notifications" element={<RoleGuard><Notifications /></RoleGuard>} />
                <Route path="/karigars" element={<RoleGuard><Karigars /></RoleGuard>} />
                <Route path="/karigars/:id" element={<RoleGuard><KarigarDetails /></RoleGuard>} />
                <Route path="/staff" element={<RoleGuard><StaffManagement /></RoleGuard>} />
                <Route path="/inventory" element={<RoleGuard><Inventory /></RoleGuard>} />
                <Route path="/" element={<Navigate to="/dashboard" replace />} />
              </Route>

              {/* Wildcard 404 Route */}
              <Route path="*" element={<NotFound />} />
            </Routes>
          </BrowserRouter>
        </AuthProvider>
      </LanguageProvider>
    </ThemeProvider>
  );
};

export default App;
