import React from 'react';

export class ErrorBoundary extends React.Component {
  constructor(props) {
    super(props);
    this.state = { hasError: false, error: null };
  }

  static getDerivedStateFromError(error) {
    return { hasError: true, error };
  }

  componentDidCatch(error, info) {
    console.error('[ErrorBoundary] Unhandled render error:', error, info);
  }

  handleReload = () => {
    this.setState({ hasError: false, error: null });
    window.location.href = '/dashboard';
  };

  render() {
    if (this.state.hasError) {
      return (
        <div className="min-h-screen w-full flex items-center justify-center bg-bg-primary p-6">
          <div className="max-w-md w-full rounded-2xl border border-border-medium bg-bg-secondary p-8 text-center shadow-sm">
            <h1 className="text-xl font-bold text-text-main">Something went wrong</h1>
            <p className="mt-2 text-sm text-text-muted">
              An unexpected error occurred while displaying this page. Your saved data is safe.
            </p>
            <button
              type="button"
              onClick={this.handleReload}
              className="mt-6 px-5 py-2.5 rounded-xl bg-color-accent-purple text-white-forced font-bold cursor-pointer"
            >
              Return to dashboard
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}

export default ErrorBoundary;
