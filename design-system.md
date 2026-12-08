# HULAM Resident App — Design System (High-Contrast Field Pass)

*Locked in Phase 3 Round 4 from the approved [Handover Pass hero screen](designs/final/handover-pass.html). Designed to map directly to Flutter's [resident_theme.dart](mobile/lib/resident_theme.dart) and [resident_ui.dart](mobile/lib/resident_ui.dart).*

## 1. Color Tokens & Semantic Roles

| Token | Hex | Flutter Mapping | Role |
|---|---|---|---|
| `color.brand.forest` | `#193E31` | `forest` | Primary brand header, active card border, primary button fill |
| `color.brand.forestDeep` | `#112B22` | Pressed state | Primary button pressed / hover state |
| `color.brand.forestTint` | `#E8F1EC` | Subtle surface | Step badges and soft brand callouts |
| `color.canvas.bg` | `#F3F4F2` | `surfaceContainerLowest` | Main app background (reduces outdoor glare vs. stark white) |
| `color.canvas.surface` | `#FFFFFF` | `surface` | Cards, active step sheet, bottom bar |
| `color.ink.primary` | `#141C18` | `onSurface` | Primary headings and body |
| `color.ink.muted` | `#505E56` | `onSurfaceVariant` | Secondary copy, timestamps, captions |
| `color.border.subtle` | `#DDE3DE` | `outlineVariant` | Default card borders and dividers |
| `color.border.dashed` | `#BFC9C2` | Custom dashed | Locked-step bridge and upcoming disabled gates |
| `color.status.success.fg / bg` | `#1E6B3F` / `#DDF1E3` | `HulamTone.success` | Completed steps, approved listings, deposit confirmed |
| `color.status.attention.fg / bg` | `#7A4206` / `#FDEBCF` | `HulamTone.attention` | *"Your turn"* banners, pending review, in-person deposit prompt |
| `color.status.danger.fg / bg` | `#9B2C1E` / `#FBE4DF` | `HulamTone.danger` | Overdue alerts, rejected listings, network/conflict errors |
| `color.status.info.fg / bg` | `#1F4E7A` / `#E1ECF7` | `HulamTone.info` | *"Waiting on neighbor"* banners, in-flight saving state |

## 2. Typography Scale

- **Font family:** Platform system sans (`Roboto` on Android) with `font-variant-numeric: tabular-nums` (`FontFeature.tabularFigures()`) on all `₱` amounts, dates, and `11:59 PM` deadlines.
- **Scale:**
  - `title.hero`: 20px / 800 weight / 1.22 line-height (`-0.02em` tracking) — Screen / Item titles in dark header.
  - `title.step`: 18px / 800 weight — Active Step Card heading.
  - `title.card`: 14–15px / 700 weight — List item titles, completed step pills.
  - `body.md`: 13.5–14px / 400 weight / 1.5 line-height — Plain-English instructions and error explanations.
  - `label.kicker`: 11.5–12px / 800 weight / uppercase (`+0.03em` tracking) — Turn banners, section headers.
  - `caption`: 12px / 500–600 weight — Timestamps (`Asia/Manila`), helper captions.

## 3. Spacing, Radii & Elevation (4pt Grid)

- **Spacing (`HulamSpace`):** `xs: 4`, `sm: 8`, `md: 12`, `lg: 16`, `xl: 24`, `xxl: 32`.
- **Radii (`HulamRadius`):** `sm: 10`, `md: 14`, `lg: 18–22` (22px top radius on overlapping Field Pass sheets; `999px` for status pills).
- **Elevation:** Flat 1px bordered cards by default; reserve `0 12px 28px rgba(25, 62, 49, 0.12)` + 2px `forest` border exclusively for the **Active Step Card** so the eye lands on it immediately.

## 4. Iconography

- Crisp 2px stroke rounded vector icons (Material Rounded / Lucide-style, 16–20px). Never use raw emojis for functional status or locks.
- **Accessibility rule:** Every icon-bearing status badge MUST pair an icon with a text label (never color alone).

## 5. Core Components & States

1. **Field Pass Header + 4-Notch Meter:** Dark `forest` background, back link (≥48dp), wrapping role pill (*Borrowing* / *Lending*), 4-segment progress meter (`done` mint green, `active` warm amber, `danger` soft coral), item title, and 2-column `minmax(0, 1fr)` date + `₱` fee cards.
2. **Active Step + Lock Bridge Card:** Top turn strip (`aria-live="polite"` / `Semantics(liveRegion: true)`), plain-English guidance, inline `danger` error box (when failed), 52dp+ primary CTA (disabled with *"Saving…"* label while in flight), optional low-emphasis secondary button (*Decline* in Step 1 only), and dashed bottom lock bridge showing what unlocks next.
3. **Chronological Step Pills:** Always rendered in strict **1 → 2 → 3 → 4** order (completed steps collapse into compact single-line pills above the active card).
4. **3-Tab Bottom Navigation:** `Explore`, `Activity` (with action-needed count badge), `My Listings` — ≥48dp tap targets, clear icon + label.
5. **Day 1 Empty State:** Centered calm icon container, plain explanation of how HULAM works, and one primary `forest` CTA (*Browse items* or *Post your first tool*).

## 6. Usage Rules

- **Strict 360dp safety:** Every horizontal row must wrap or truncate cleanly (`min-width: 0` / `Expanded` in Flutter) — zero horizontal overflow.
- **One primary action per screen:** Never put two filled `forest` buttons side by side.
- **Duplicate-submit protection:** Every mutation CTA locks while awaiting Supabase RPC response.
- **Zero backend drift:** UI renders strictly from existing Supabase tables/RPCs; no online payment or chat chrome.
