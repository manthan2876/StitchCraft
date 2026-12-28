/* src/features/dashboard/components/WeeklyStitchingChart.jsx */
import Card from '../../../components/common/Card';
import { formatCurrency } from '../../../utils/formatters';

const SVG_WIDTH = 500;
const SVG_HEIGHT = 160;
const BASE_Y = 140;
const TOP_Y = 28;
const X_COORDS = [20, 96.7, 173.3, 250, 326.7, 403.3, 480];

/**
 * Monotone cubic interpolation (never overshoots above peaks or dips below 0).
 */
const buildSmoothPath = (points) => {
  if (points.length === 0) return '';
  if (points.length === 1) return `M ${points[0][0]},${points[0][1]}`;

  const n = points.length;
  const slopes = [];
  for (let i = 0; i < n - 1; i++) {
    const dx = points[i + 1][0] - points[i][0];
    const dy = points[i + 1][1] - points[i][1];
    slopes.push(dx === 0 ? 0 : dy / dx);
  }

  const tangents = new Array(n).fill(0);
  tangents[0] = slopes[0];
  tangents[n - 1] = slopes[n - 2];

  for (let i = 1; i < n - 1; i++) {
    if (slopes[i - 1] * slopes[i] <= 0) {
      // Local extremum or flat segment -> zero tangent avoids overshoot/dip
      tangents[i] = 0;
    } else {
      tangents[i] = (slopes[i - 1] + slopes[i]) / 2;
    }
  }

  // Clamp tangents to preserve monotonicity
  for (let i = 0; i < n - 1; i++) {
    if (slopes[i] === 0) {
      tangents[i] = 0;
      tangents[i + 1] = 0;
    } else {
      const a = tangents[i] / slopes[i];
      const b = tangents[i + 1] / slopes[i];
      const s = a * a + b * b;
      if (s > 9) {
        const tau = 3 / Math.sqrt(s);
        tangents[i] = tau * a * slopes[i];
        tangents[i + 1] = tau * b * slopes[i];
      }
    }
  }

  let d = `M ${points[0][0]},${points[0][1]}`;
  for (let i = 0; i < n - 1; i++) {
    const [x0, y0] = points[i];
    const [x1, y1] = points[i + 1];
    const dx = (x1 - x0) / 3;
    const cx1 = x0 + dx;
    const cy1 = Math.min(BASE_Y, Math.max(TOP_Y, y0 + tangents[i] * dx));
    const cx2 = x1 - dx;
    const cy2 = Math.min(BASE_Y, Math.max(TOP_Y, y1 - tangents[i + 1] * dx));
    d += ` C ${cx1.toFixed(2)},${cy1.toFixed(2)} ${cx2.toFixed(2)},${cy2.toFixed(2)} ${x1},${y1}`;
  }
  return d;
};

const DEFAULT_DAY_KEYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

export const WeeklyStitchingChart = ({
  chartData = [0, 0, 0, 0, 0, 0, 0],
  incomeData = [0, 0, 0, 0, 0, 0, 0],
  dayLabels = null,
  activeDayIdx = 6,
  setActiveDayIdx,
  t,
}) => {
  const resolvedLabels =
    Array.isArray(dayLabels) && dayLabels.length === 7
      ? dayLabels
      : DEFAULT_DAY_KEYS.map((key) => ({ key, dayNum: null }));

  const safeData = X_COORDS.map((_, i) => {
    const num = Number(chartData[i] ?? 0);
    return Number.isFinite(num) && num >= 0 ? num : 0;
  });

  const safeIncome = X_COORDS.map((_, i) => {
    const num = Number(incomeData[i] ?? 0);
    return Number.isFinite(num) && num >= 0 ? num : 0;
  });

  const maxVal = Math.max(...safeData, ...safeIncome, 1);
  const hasAnyOrders = safeData.some((v) => v > 0);
  const hasAnyIncome = safeIncome.some((v) => v > 0);
  const hasAnyData = hasAnyOrders || hasAnyIncome;
  const plotHeight = BASE_Y - TOP_Y;

  const orderPoints = X_COORDS.map((x, i) => {
    const val = safeData[i];
    const y = hasAnyData ? BASE_Y - (val / maxVal) * plotHeight : BASE_Y;
    return [x, y];
  });

  const incomePoints = X_COORDS.map((x, i) => {
    const val = safeIncome[i];
    const y = hasAnyData ? BASE_Y - (val / maxVal) * plotHeight : BASE_Y;
    return [x, y];
  });

  const safeActiveIdx = Math.min(Math.max(Number(activeDayIdx) || 0, 0), 6);
  const linePath = buildSmoothPath(orderPoints);
  const fillPath = `${linePath} L ${X_COORDS[6]},${BASE_Y} L ${X_COORDS[0]},${BASE_Y} Z`;
  const incomeLinePath = buildSmoothPath(incomePoints);
  const incomeFillPath = `${incomeLinePath} L ${X_COORDS[6]},${BASE_Y} L ${X_COORDS[0]},${BASE_Y} Z`;

  const activeOrderPoint = orderPoints[safeActiveIdx];
  const activeIncomePoint = incomePoints[safeActiveIdx];
  const activeVal = safeData[safeActiveIdx];
  const activeIncomeVal = safeIncome[safeActiveIdx];

  const orderDotLeftPct = (activeOrderPoint[0] / SVG_WIDTH) * 100;
  const orderDotTopPct = (activeOrderPoint[1] / SVG_HEIGHT) * 100;
  const incomeDotLeftPct = (activeIncomePoint[0] / SVG_WIDTH) * 100;
  const incomeDotTopPct = (activeIncomePoint[1] / SVG_HEIGHT) * 100;

  const highestDotTopPct = Math.min(orderDotTopPct, incomeDotTopPct);
  const tooltipLeftPct = Math.min(Math.max(orderDotLeftPct, 14), 86);
  const tooltipTopPct = Math.max(highestDotTopPct - 28, 4);

  const ordersLabel = t('ordersValueLabel') === 'ordersValueLabel' ? 'Orders Value' : t('ordersValueLabel');
  const incomeLabel = t('incomeReceivedLabel') === 'incomeReceivedLabel' ? 'Income Received' : t('incomeReceivedLabel');

  return (
    <Card className="flex flex-col gap-5">
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2">
        <div>
          <h3 className="text-lg font-bold text-text-main tracking-wide">{t('weeklyStitching')}</h3>
          <p className="text-xs text-text-muted mt-0.5">{t('weeklyStitchingSub')}</p>
        </div>

        <div className="flex items-center gap-4 text-[11px] font-semibold text-text-muted">
          <span className="inline-flex items-center gap-1.5">
            <span
              className="w-2.5 h-2.5 rounded-full"
              style={{ backgroundColor: 'var(--color-accent-purple)' }}
            />
            {ordersLabel}
          </span>
          <span className="inline-flex items-center gap-1.5">
            <span
              className="w-2.5 h-2.5 rounded-full"
              style={{ backgroundColor: 'var(--color-accent-emerald, #10b981)' }}
            />
            {incomeLabel}
          </span>
        </div>
      </div>

      <div className="relative bg-bg-secondary border border-border-subtle rounded-xl overflow-hidden h-[192px] px-0 py-0">
        {/* Horizontal SVG graph */}
        <svg
          className="w-full h-full block"
          viewBox={`0 0 ${SVG_WIDTH} ${SVG_HEIGHT}`}
          preserveAspectRatio="none"
        >
          <defs>
            <linearGradient id="weeklyWaveFill" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor="var(--color-accent-purple)" stopOpacity="0.28" />
              <stop offset="100%" stopColor="var(--color-accent-purple)" stopOpacity="0.02" />
            </linearGradient>
            <linearGradient id="weeklyIncomeFill" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor="var(--color-accent-emerald, #10b981)" stopOpacity="0.22" />
              <stop offset="100%" stopColor="var(--color-accent-emerald, #10b981)" stopOpacity="0.01" />
            </linearGradient>
          </defs>

          {[TOP_Y, (TOP_Y + BASE_Y) / 2, BASE_Y].map((gy) => (
            <line
              key={gy}
              x1={X_COORDS[0]}
              y1={gy}
              x2={X_COORDS[6]}
              y2={gy}
              stroke="var(--color-border-subtle)"
              strokeWidth="1"
            />
          ))}

          <path d={fillPath} fill="url(#weeklyWaveFill)" />
          <path d={incomeFillPath} fill="url(#weeklyIncomeFill)" />

          <path
            d={linePath}
            fill="none"
            stroke="var(--color-accent-purple)"
            strokeWidth="2.5"
            vectorEffect="non-scaling-stroke"
            strokeLinecap="round"
            strokeLinejoin="round"
          />

          <path
            d={incomeLinePath}
            fill="none"
            stroke="var(--color-accent-emerald, #10b981)"
            strokeWidth="2.5"
            vectorEffect="non-scaling-stroke"
            strokeLinecap="round"
            strokeLinejoin="round"
          />

          {orderPoints.map((p, idx) => (
            <rect
              key={idx}
              x={p[0] - 38}
              y="0"
              width="76"
              height={SVG_HEIGHT}
              fill="transparent"
              className="cursor-pointer"
              onMouseEnter={() => setActiveDayIdx(idx)}
              onClick={() => setActiveDayIdx(idx)}
            />
          ))}
        </svg>

        {/* Active dots stay perfectly round at every viewport width */}
        <div
          className="absolute w-3.5 h-3.5 rounded-full pointer-events-none transition-all duration-150 -translate-x-1/2 -translate-y-1/2 border-2"
          style={{
            left: `${orderDotLeftPct}%`,
            top: `${orderDotTopPct}%`,
            backgroundColor: 'var(--color-accent-purple)',
            borderColor: 'var(--color-bg-secondary)',
          }}
        />
        <div
          className="absolute w-3.5 h-3.5 rounded-full pointer-events-none transition-all duration-150 -translate-x-1/2 -translate-y-1/2 border-2"
          style={{
            left: `${incomeDotLeftPct}%`,
            top: `${incomeDotTopPct}%`,
            backgroundColor: 'var(--color-accent-emerald, #10b981)',
            borderColor: 'var(--color-bg-secondary)',
          }}
        />

        {/* Crisp tooltip showing both Orders and Income for active day */}
        <div
          className="absolute px-2.5 py-1.5 rounded-lg text-[10px] font-bold transition-all duration-150 -translate-x-1/2 pointer-events-none select-none z-10 whitespace-nowrap tabular-nums bg-bg-modal border border-border-medium shadow-lg flex flex-col gap-0.5"
          style={{
            left: `${tooltipLeftPct}%`,
            top: `${tooltipTopPct}%`,
          }}
        >
          <span className="inline-flex items-center gap-1.5 text-text-main">
            <span
              className="w-2 h-2 rounded-full"
              style={{ backgroundColor: 'var(--color-accent-purple)' }}
            />
            {formatCurrency(activeVal)}
          </span>
          <span className="inline-flex items-center gap-1.5 text-text-main">
            <span
              className="w-2 h-2 rounded-full"
              style={{ backgroundColor: 'var(--color-accent-emerald, #10b981)' }}
            />
            {formatCurrency(activeIncomeVal)}
          </span>
        </div>
      </div>

      <div className="grid grid-cols-7 text-center text-[11px] font-semibold text-text-muted">
        {resolvedLabels.map((item, idx) => (
          <button
            type="button"
            key={item.dateKey || `${item.key}-${idx}`}
            className={`cursor-pointer transition-colors py-1 rounded-md flex flex-col items-center leading-tight ${
              safeActiveIdx === idx
                ? 'text-color-accent-purple font-bold'
                : 'hover:text-text-main'
            }`}
            onMouseEnter={() => setActiveDayIdx(idx)}
            onClick={() => setActiveDayIdx(idx)}
          >
            <span>{t(item.key)}</span>
            {item.dayNum != null && (
              <span className="text-[10px] opacity-70 tabular-nums mt-0.5">
                {item.dayNum}
              </span>
            )}
          </button>
        ))}
      </div>
    </Card>
  );
};

export default WeeklyStitchingChart;
