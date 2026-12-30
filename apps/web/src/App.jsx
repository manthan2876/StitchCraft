import { BrowserRouter, Routes, Route, Navigate, useLocation, useNavigate } from 'react-router-dom';
import ErrorBoundary from './components/common/ErrorBoundary';
import { ThemeProvider } from './context/ThemeContext';
import { LanguageProvider } from './context/LanguageContext';
import { AuthProvider } from './context/AuthContext';
import AppLayout from './components/layout/AppLayout';
import Login from './pages/Login';
import Signup from './pages/Signup';
import ForgotPassword from './pages/ForgotPassword';
import ResetPassword from './pages/ResetPassword';
import Onboarding from './pages/Onboarding';
import Dashboard from './pages/Dashboard';
import Profile from './pages/Profile';
import Customers from './pages/Customers';
import CustomerDetails from './pages/CustomerDetails';
import Families from './pages/Families';
import FamilyDetails from './pages/FamilyDetails';
import Orders from './pages/Orders';
import OrderDetails from './pages/OrderDetails';
import NewOrder from './pages/NewOrder';
import EditOrder from './pages/EditOrder';
import Payments from './pages/Payments';
import GarmentCatalog from './pages/GarmentCatalog';
import PublicInvoice from './pages/PublicInvoice';
import NotFound from './pages/NotFound';
import { useAuth } from './hooks/useAuth';

const RoleGuard = ({ children }) => children;

export const App = () => {
  return (
    <ErrorBoundary>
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
              <Route path="/onboarding" element={<Onboarding />} />
              
              {/* Customer Guest Invoice Route (supports both /invoice/:id and /invoice/share/:id) */}
              <Route path="/invoice/:id" element={<PublicInvoice />} />
              <Route path="/invoice/share/:id" element={<PublicInvoice />} />

              {/* Authenticated Application Shell */}
              <Route element={<AppLayout />}>
                <Route path="/dashboard" element={<RoleGuard><Dashboard /></RoleGuard>} />
                <Route path="/profile" element={<RoleGuard><Profile /></RoleGuard>} />
                <Route path="/families" element={<RoleGuard><Families /></RoleGuard>} />
                <Route path="/families/:id" element={<RoleGuard><FamilyDetails /></RoleGuard>} />
                <Route path="/customers" element={<RoleGuard><Customers /></RoleGuard>} />
                <Route path="/customers/:id" element={<RoleGuard><CustomerDetails /></RoleGuard>} />
                <Route path="/orders" element={<RoleGuard><Orders /></RoleGuard>} />
                <Route path="/orders/:id" element={<RoleGuard><OrderDetails /></RoleGuard>} />
                <Route path="/new-order" element={<RoleGuard><NewOrder /></RoleGuard>} />
                <Route path="/orders/:id/edit" element={<RoleGuard><EditOrder /></RoleGuard>} />
                <Route path="/payments" element={<RoleGuard><Payments /></RoleGuard>} />
                <Route path="/catalog" element={<RoleGuard><GarmentCatalog /></RoleGuard>} />
                <Route path="/" element={<Navigate to="/dashboard" replace />} />
              </Route>

              {/* Wildcard 404 Route */}
              <Route path="*" element={<NotFound />} />
            </Routes>
          </BrowserRouter>
        </AuthProvider>
      </LanguageProvider>
    </ThemeProvider>
    </ErrorBoundary>
  );
};

export default App;
