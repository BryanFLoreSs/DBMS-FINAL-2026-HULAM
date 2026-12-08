export const peso = new Intl.NumberFormat('en-PH', {
  style: 'currency',
  currency: 'PHP',
  maximumFractionDigits: 2,
});

export function manila(timestamp) {
  if (!timestamp) return '—';
  return new Date(timestamp).toLocaleString('en-PH', {
    timeZone: 'Asia/Manila',
    dateStyle: 'medium',
    timeStyle: 'short',
  });
}

export function day(date) {
  if (!date) return '—';
  return new Date(`${date}T00:00:00+08:00`).toLocaleDateString('en-PH', {
    timeZone: 'Asia/Manila',
    weekday: 'short',
    month: 'short',
    day: 'numeric',
  });
}

export function shortDate(dateStr) {
  if (!dateStr) return '—';
  return new Date(`${dateStr}T00:00:00+08:00`).toLocaleDateString('en-PH', {
    timeZone: 'Asia/Manila',
    month: 'short',
    day: 'numeric',
  });
}

export function dateRange(start, end) {
  if (!start) return '—';
  return start === end || !end ? day(start) : `${day(start)} – ${day(end)}`;
}

export function downloadCsvFile(filenamePrefix, csv) {
  const stamp = new Date().toISOString().slice(0, 10);
  const blob = new Blob([`\uFEFF${csv}`], { type: 'text/csv;charset=utf-8' });
  const urlObj = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = urlObj;
  link.download = `${filenamePrefix}-${stamp}.csv`;
  document.body.appendChild(link);
  link.click();
  link.remove();
  window.setTimeout(() => URL.revokeObjectURL(urlObj), 1000);
}
