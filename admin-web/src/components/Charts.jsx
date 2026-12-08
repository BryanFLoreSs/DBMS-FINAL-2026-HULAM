import React from 'react';
import { shortDate } from '../lib/formatters.js';

export function TrendChart({ points, valueKey, formatValue, label }) {
  if (!points || points.length === 0) {
    return <p className="muted chart-empty">No paid activity in this period yet.</p>;
  }

  const values = points.map(point => Number(point[valueKey] || 0));
  const maxVal = Math.max(...values, 1);
  const width = 560;
  const height = 160;
  const padX = 16;
  const padY = 16;
  const innerW = width - padX * 2;
  const innerH = height - padY * 2;

  const coords = points.map((point, index) => {
    const x = points.length === 1 ? width / 2 : padX + (index / (points.length - 1)) * innerW;
    const y = padY + innerH - (Number(point[valueKey] || 0) / maxVal) * innerH;
    return { x, y, point };
  });

  const polyline = coords.map(c => `${c.x.toFixed(1)},${c.y.toFixed(1)}`).join(' ');
  const area = `${padX},${padY + innerH} ${polyline} ${coords[coords.length - 1].x.toFixed(1)},${padY + innerH}`;

  return (
    <div className="trend-chart">
      <svg viewBox={`0 0 ${width} ${height}`} role="img" aria-label={label} preserveAspectRatio="none">
        <defs>
          <linearGradient id="hulamTrendFill" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="var(--primary)" stopOpacity="0.24" />
            <stop offset="100%" stopColor="var(--primary)" stopOpacity="0.01" />
          </linearGradient>
        </defs>
        <line x1={padX} y1={padY + innerH} x2={width - padX} y2={padY + innerH} stroke="var(--line)" strokeWidth="1" />
        <polygon points={area} fill="url(#hulamTrendFill)" />
        <polyline fill="none" stroke="var(--primary)" strokeWidth="2.5" strokeLinejoin="round" strokeLinecap="round" points={polyline} />
        {coords.map(({ x, y, point }) => (
          <circle key={point.bucket_date} cx={x} cy={y} r="3.5" fill="var(--primary)">
            <title>{`${shortDate(point.bucket_date)}: ${formatValue(point[valueKey])}`}</title>
          </circle>
        ))}
      </svg>
      <div className="trend-axis">
        <span>{shortDate(points[0].bucket_date)}</span>
        <span>Peak: {formatValue(maxVal)}</span>
        <span>{shortDate(points[points.length - 1].bucket_date)}</span>
      </div>
    </div>
  );
}

export function HorizontalBarChart({ items, emptyText = 'No data yet.' }) {
  if (!items || items.length === 0) {
    return <p className="muted chart-empty">{emptyText}</p>;
  }
  const max = Math.max(...items.map(item => Number(item.value || 0)), 1);
  return (
    <div className="bar-list">
      {items.map(item => {
        const pct = Math.max(2, Math.round((Number(item.value || 0) / max) * 100));
        return (
          <div key={item.id || item.label} className="bar-row">
            <div className="bar-header">
              <span className="bar-label">{item.label}</span>
              <span className="bar-value">{item.display ?? item.value}</span>
            </div>
            <div className="bar-track" aria-hidden="true">
              <div className="bar-fill" style={{ width: `${pct}%` }} />
            </div>
            {item.subtext && <span className="muted bar-subtext">{item.subtext}</span>}
          </div>
        );
      })}
    </div>
  );
}

export function FunnelBar({ steps }) {
  if (!steps || steps.length === 0) return null;
  const max = Math.max(...steps.map(step => Number(step.count || 0)), 1);
  return (
    <div className="funnel-list">
      {steps.map(step => {
        const pct = Math.max(4, Math.round((Number(step.count || 0) / max) * 100));
        return (
          <div key={step.label} className="funnel-step">
            <div className="bar-header">
              <span className="bar-label">{step.label}</span>
              <span className="bar-value">{step.count}{step.note ? ` · ${step.note}` : ''}</span>
            </div>
            <div className="bar-track" aria-hidden="true">
              <div className={`bar-fill ${step.tone || ''}`} style={{ width: `${pct}%` }} />
            </div>
          </div>
        );
      })}
    </div>
  );
}
