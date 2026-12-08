# Design System Master File

> **LOGIC:** When building a specific page, first check `design-system/pages/[page-name].md`.
> If that file exists, its rules **override** this Master file.
> If not, strictly follow the rules below.

---

**Project:** HULAM
**Generated:** 2026-12-04 20:09:51
**Category:** Hyperlocal Services

---

## Global Rules

### Color Palette (HULAM Forest Anchor + Swiss/Minimal Polish)

| Role | Light Hex | Dark Hex | CSS Variable | Flutter Mapping |
|------|-----------|----------|--------------|-----------------|
| Brand / Primary | `#193E31` | `#86CFA6` | `--primary` | `colorScheme.primary` (`forest`) |
| Brand Deep | `#112B22` | `#0E241C` | `--brand-deep` | `forestDeep` |
| Emerald Highlight | `#0F7656` | `#6EE7B7` | `--emerald` | `hulamEmeraldLight / Dark` |
| Warm Accent / Focus | `#C8551E` | `#F4A26B` | `--accent` / `--focus` | `colorScheme.tertiary` |
| Canvas Background | `#F2F5F2` | `#0B120F` | `--canvas` | `colorScheme.surfaceContainerLow` |
| Card Surface | `#FFFFFF` | `#131D19` | `--surface` | `colorScheme.surface` |
| Primary Ink | `#121C17` | `#E8EFEA` | `--ink` | `colorScheme.onSurface` |
| Muted Ink | `#4B5A52` | `#9EB0A5` | `--muted` | `colorScheme.onSurfaceVariant` |
| Border / Divider | `#DBE3DE` | `#25332C` | `--line` | `colorScheme.outlineVariant` |
| Success (fg / bg) | `#16653A` / `#DCF4E4` | `#8EE0AE` / `#153825` | `--success` | `HulamTone.success` |
| Attention (fg / bg) | `#8A4604` / `#FEECD0` | `#F7C97E` / `#3B290B` | `--attention` | `HulamTone.attention` |
| Danger (fg / bg) | `#9E281B` / `#FCE4DF` | `#F5B1A4` / `#4A1C15` | `--danger` | `HulamTone.danger` |
| Info (fg / bg) | `#1B4F7D` / `#E0EEF9` | `#A3CAF2` / `#142C44` | `--info` | `HulamTone.info` |

**Color Notes:** Anchored in HULAM Forest Green (`#193E31`), elevated with Swiss/Minimal contrast discipline, Emerald KPI highlights, Warm Terracotta focus/accent, and full WCAG AA light/dark parity.

### Typography

- **Display / Headings:** Plus Jakarta Sans (Web) / Platform System Sans bold tight tracking (Flutter)
- **Body / Tables:** Inter (Web) / Platform System Sans (Flutter) with `tabular-nums` (`FontFeature.tabularFigures()`) on all `₱` amounts, dates, metrics, and IDs.
- **Google Fonts:** [Plus Jakarta Sans + Inter](https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Plus+Jakarta+Sans:wght@600;700;800&display=swap)

### Spacing Variables

| Token | Value | Usage |
|-------|-------|-------|
| `--space-xs` | `4px` / `0.25rem` | Tight gaps |
| `--space-sm` | `8px` / `0.5rem` | Icon gaps, inline spacing |
| `--space-md` | `16px` / `1rem` | Standard padding |
| `--space-lg` | `24px` / `1.5rem` | Section padding |
| `--space-xl` | `32px` / `2rem` | Large gaps |
| `--space-2xl` | `48px` / `3rem` | Section margins |
| `--space-3xl` | `64px` / `4rem` | Hero padding |

### Shadow Depths

| Level | Value | Usage |
|-------|-------|-------|
| `--shadow-sm` | `0 1px 2px rgba(0,0,0,0.05)` | Subtle lift |
| `--shadow-md` | `0 4px 6px rgba(0,0,0,0.1)` | Cards, buttons |
| `--shadow-lg` | `0 10px 15px rgba(0,0,0,0.1)` | Modals, dropdowns |
| `--shadow-xl` | `0 20px 25px rgba(0,0,0,0.15)` | Hero images, featured cards |

---

## Component Specs

### Buttons

```css
/* Primary Button */
.btn-primary {
  background: #EA580C;
  color: white;
  padding: 12px 24px;
  border-radius: 8px;
  font-weight: 600;
  transition: all 200ms ease;
  cursor: pointer;
}

.btn-primary:hover {
  opacity: 0.9;
  transform: translateY(-1px);
}

/* Secondary Button */
.btn-secondary {
  background: transparent;
  color: #059669;
  border: 2px solid #059669;
  padding: 12px 24px;
  border-radius: 8px;
  font-weight: 600;
  transition: all 200ms ease;
  cursor: pointer;
}
```

### Cards

```css
.card {
  background: #ECFDF5;
  border-radius: 12px;
  padding: 24px;
  box-shadow: var(--shadow-md);
  transition: all 200ms ease;
  cursor: pointer;
}

.card:hover {
  box-shadow: var(--shadow-lg);
  transform: translateY(-2px);
}
```

### Inputs

```css
.input {
  padding: 12px 16px;
  border: 1px solid #E2E8F0;
  border-radius: 8px;
  font-size: 16px;
  transition: border-color 200ms ease;
}

.input:focus {
  border-color: #059669;
  outline: none;
  box-shadow: 0 0 0 3px #05966920;
}
```

### Modals

```css
.modal-overlay {
  background: rgba(0, 0, 0, 0.5);
  backdrop-filter: blur(4px);
}

.modal {
  background: white;
  border-radius: 16px;
  padding: 32px;
  box-shadow: var(--shadow-xl);
  max-width: 500px;
  width: 90%;
}
```

---

## Style Guidelines

**Style:** Minimalism & Swiss Style

**Keywords:** Clean, simple, spacious, functional, white space, high contrast, geometric, sans-serif, grid-based, essential

**Best For:** Enterprise apps, dashboards, documentation sites, SaaS platforms, professional tools

**Key Effects:** Subtle hover (200-250ms), smooth transitions, sharp shadows if any, clear type hierarchy, fast loading

### Page Pattern

**Pattern Name:** Funnel (3-Step Conversion)

- **Conversion Strategy:** Progressive disclosure. Show only essential info per step. Use progress indicators. Multiple CTAs.
- **CTA Placement:** Each step: mini-CTA. Final: main CTA
- **Section Order:** Hero > Step 1 (problem) > Step 2 (solution) > Step 3 (action) > CTA progression

---

## Anti-Patterns (Do NOT Use)

- ❌ No map
- ❌ Hidden reviews

### Additional Forbidden Patterns

- ❌ **Emojis as icons** — Use SVG icons (Heroicons, Lucide, Simple Icons)
- ❌ **Missing cursor:pointer** — All clickable elements must have cursor:pointer
- ❌ **Layout-shifting hovers** — Avoid scale transforms that shift layout
- ❌ **Low contrast text** — Maintain 4.5:1 minimum contrast ratio
- ❌ **Instant state changes** — Always use transitions (150-300ms)
- ❌ **Invisible focus states** — Focus states must be visible for a11y

---

## Pre-Delivery Checklist

Before delivering any UI code, verify:

- [ ] No emojis used as icons (use SVG instead)
- [ ] All icons from consistent icon set (Heroicons/Lucide)
- [ ] `cursor-pointer` on all clickable elements
- [ ] Hover states with smooth transitions (150-300ms)
- [ ] Light mode: text contrast 4.5:1 minimum
- [ ] Focus states visible for keyboard navigation
- [ ] `prefers-reduced-motion` respected
- [ ] Responsive: 375px, 768px, 1024px, 1440px
- [ ] No content hidden behind fixed navbars
- [ ] No horizontal scroll on mobile
