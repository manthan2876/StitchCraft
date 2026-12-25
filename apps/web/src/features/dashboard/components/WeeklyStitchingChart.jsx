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

export const WeeklyStitchingChart = ({
  chartData = [0, 0, 0, 0, 0, 0, 0],
  activeDayIdx = 0,
  setActiveDayIdx,
  t,
}) => {
  const safeData = X_COORDS.map((_, i) => {
    const num = Number(chartData[i] ?? 0);
    return Number.isFinite(num) && num >= 0 ? num : 0;
  });

  const maxVal = Math.max(...safeData, 1);
  const hasAnyData = safeData.some((v) => v > 0);
  const plotHeight = BASE_Y - TOP_Y;

  const points = X_COORDS.map((x, i) => {
    const val = safeData[i];
    const y = hasAnyData ? BASE_Y - (val / maxVal) * plotHeight : BASE_Y;
    return [x, y];
  });

  const safeActiveIdx = Math.min(Math.max(Number(activeDayIdx) || 0, 0), 6);
  const linePath = buildSmoothPath(points);
  const fillPath = `${linePath} L ${X_COORDS[6]},${BASE_Y} L ${X_COORDS[0]},${BASE_Y} Z`;
  const activePoint = points[safeActiveIdx];
  const activeVal = safeData[safeActiveIdx];

  const dotLeftPct = (activePoint[0] / SVG_WIDTH) * 100;
  const dotTopPct = (activePoint[1] / SVG_HEIGHT) * 100;
  const tooltipLeftPct = Math.min(Math.max(dotLeftPct, 10), 90);
  const tooltipTopPct = Math.max(dotTopPct - 24, 4);

  return (
    <Card className="flex flex-col gap-5">
      <div>
        <h3 className="text-lg font-bold text-text-main tracking-wide">{t('weeklyStitching')}</h3>
        <p className="text-xs text-text-muted mt-0.5">{t('weeklyStitchingSub')}</p>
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
              <stop offset="0%" stopColor="var(--color-accent-purple)" stopOpacity="0.32" />
              <stop offset="100%" stopColor="var(--color-accent-purple)" stopOpacity="0.02" />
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
          <path
            d={linePath}
            fill="none"
            stroke="var(--color-accent-purple)"
            strokeWidth="2.5"
            vectorEffect="non-scaling-stroke"
            strokeLinecap="round"
            strokeLinejoin="round"
          />

          {points.map((p, idx) => (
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

        {/* HTML dot stays perfectly round at every viewport width */}
        <div
          className="absolute w-3.5 h-3.5 rounded-full pointer-events-none transition-all duration-150 -translate-x-1/2 -translate-y-1/2 border-2"
          style={{
            left: `${dotLeftPct}%`,
            top: `${dotTopPct}%`,
            backgroundColor: 'var(--color-accent-purple)',
            borderColor: 'var(--color-bg-secondary)',
          }}
        />

        {/* Crisp tooltip anchored directly above the active dot */}
        <div
          className="absolute px-2.5 py-1 rounded-lg text-[11px] font-bold transition-all duration-150 -translate-x-1/2 pointer-events-none select-none z-10 whitespace-nowrap tabular-nums"
          style={{
            left: `${tooltipLeftPct}%`,
            top: `${tooltipTopPct}%`,
            backgroundColor: 'var(--color-accent-purple)',
            color: 'var(--color-text-inverse)',
          }}
        >
          {formatCurrency(activeVal)}
        </div>
      </div>

      <div className="grid grid-cols-7 text-center text-[11px] font-semibold text-text-muted">
        {['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'].map((key, idx) => (
          <button
            type="button"
            key={key}
            className={`cursor-pointer transition-colors py-1 rounded-md ${
              safeActiveIdx === idx
                ? 'text-color-accent-purple font-bold'
                : 'hover:text-text-main'
            }`}
            onMouseEnter={() => setActiveDayIdx(idx)}
            onClick={() => setActiveDayIdx(idx)}
          >
            {t(key)}
          </button>
        ))}
      </div>
    </Card>
  );
};

export default WeeklyStitchingChart;
