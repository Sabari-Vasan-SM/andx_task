# ANDX Lab Monochrome — Stitch Design System & Screen Specification

Synthesized from `andx_lab_monochrome_design_system.md`, `andx_lab_splash/code.html`, `select_fixture_account/code.html`, `account_alice/code.html`, `prepare_confirm_transfer/code.html`, and `0d7b1cb59166f88bc711e752d8f65a5969683f40_0d7b1c.png/screen.png`.

---

## 1. Design Tokens

### Colors (Strictly Monochrome + Semantic Error)
| Token | Light Hex | Dark Hex | Usage |
| :--- | :--- | :--- | :--- |
| `primary` | `#000000` | `#FFFFFF` | Primary CTAs, active borders, status dots |
| `on-primary` | `#FFFFFF` | `#1C1B1B` | Text/icons on primary fill |
| `primary-container` | `#1C1B1B` | `#2B2A2A` | Primary hover/pressed container |
| `secondary` | `#5F5E5E` | `#C9C6C5` | Secondary accents |
| `surface` / `background` | `#FFFFFF` | `#141313` | Main scaffold canvas |
| `surface-container-low` | `#F7F7F7` | `#1C1B1B` | Elevated review/balance cards, icon buttons, status pills |
| `surface-container` | `#F1F1F1` | `#201F1F` | Asset badge, subtle fills |
| `surface-container-high` | `#EBEBEB` | `#2B2A2A` | Skeleton shimmer highlight / secondary container |
| `surface-container-highest` | `#E2E2E2` | `#353434` | Disabled primary button background |
| `on-surface` | `#1C1B1B` | `#E5E2E1` | Primary text & icons |
| `on-surface-variant` | `#444748` | `#C4C7C7` | Subtitles, metadata, disabled CTA text |
| `outline` | `#747878` | `#8E9192` | Focused/active input borders, pending badge border |
| `outline-variant` | `#DCDCDC` | `#444748` | `1px` hairline card/list/divider borders |
| `error` | `#BA1A1A` | `#FFB4AB` | Validation errors & destructive borders (`2px`) |
| `error-container` | `#FFDAD6` | `#93000A` | Error banner background |
| `on-error-container` | `#93000A` | `#FFDAD6` | Error banner text |

### Typography (`Poppins` + `tabular-nums` for balances, addresses, chain IDs, keys)
- `display-lg-mobile`: `30px`, `w700`, `lineHeight: 36px`, `letterSpacing: -0.5` (Splash wordmark, Balance)
- `headline-lg`: `28px`, `w600`, `lineHeight: 34px`, `letterSpacing: -0.4` (Screen title)
- `title-lg`: `18px`, `w600`, `lineHeight: 24px`, `letterSpacing: -0.1` (Top app bar title)
- `title-md`: `16px`, `w600`, `lineHeight: 22px`, `letterSpacing: 0` (Card titles, row amounts)
- `body-lg`: `15px`, `w400`, `lineHeight: 22px` (Input field text)
- `body-md`: `14px`, `w400`, `lineHeight: 20px` (Intro descriptions)
- `body-sm`: `12px`, `w400`, `lineHeight: 18px`, `letterSpacing: 0.1` (Metadata, field error, subtitles)
- `label-lg`: `14px`, `w600`, `lineHeight: 20px`, `letterSpacing: 0.1` (Button labels)
- `label-md`: `12px`, `w500`, `lineHeight: 16px`, `letterSpacing: 0.2` (Field labels, pills, badges)

### Spacing, Radii, Elevation & Motion
- **Spacing:** `gutter-xs: 4px`, `gutter-sm: 8px`, `gutter-md: 12px`, `gutter-lg: 16px`, `gutter-xl: 24px`, `section: 32px`, `page-margin: 20px`.
- **Radii:** `sm: 8px`, `md/DEFAULT: 12px` (inputs, small thumbnails), `lg: 16px` (cards, history container), `xl: 24px` (splash artwork), `full: 9999px` (pill buttons, badges, avatars).
- **Elevation:** Flat tonal layering + `1px` `outline-variant` hairline borders; subtle shadow only on floating `Transfer` FAB.
- **Motion:** `state-change: 100ms ease-out`; `surface-enter: 250ms cubic-bezier(0.2, 0, 0, 1)`.

---

## 2. Screen Specifications

### Screen 1: `ANDX Lab — Splash` (`andx_lab_splash`)
- **Canvas:** `surface` (`#FFFFFF`), padding `20px` horizontal, `32px` vertical, `MainAxisAlignment.spaceBetween`.
- **Top Header:** Left pill (`surface-container-low`, `1px` `outline-variant`, `rounded-full`) with `8dp` solid black dot + `chainId 31337` (`label-md`, `tabular-nums`); Right pill (`surface-container`, `1px` `outline-variant`, `rounded-full`) with `TEST` (`label-md`).
- **Center Hero:** `240x240` (`w-60 h-60`) `rounded-xl` monochrome ink illustration (cryptographic vault cube with orbiting nodes) + `ANDX Lab` (`display-lg-mobile`) + `Local EVM fixture wallet & transfer testbench` (`body-md`, `on-surface-variant`, max width `260dp`, centered).
- **Footer:** Full-width pill CTA (`Open Lab Session` + `arrow_forward` icon, `rounded-full`, `primary` fill, min height `48dp`) + `v1.0 • Fixture Mode` (`label-md`, `on-surface-variant`).

### Screen 2: `Select Fixture Account` (`select_fixture_account`)
- **Top App Bar:** `32x32` circular black badge with `terminal` icon + `ANDX Lab Session` (`title-lg`); trailing `31337` status pill (`surface-container-low`, `1px` `outline-variant`).
- **Intro:** `Select Fixture Account` (`headline-lg`) + `Lab fixture selector for alice and bob (chainId 31337, asset TEST). Not production authentication.` (`body-md`, `on-surface-variant`).
- **Account Cards (`16dp` gap):**
  - `alice` card: `rounded-lg`, `surface`, `1px` `on-surface` border, `16dp` padding; `64x64` circular monochrome ink portrait avatar (`screen.png` style), `Sign in as alice` (`title-md`), `Asset TEST • Fixture #01` (`body-sm`, `on-surface-variant`), trailing `40x40` (`>=48dp` hit target) solid black circle with white `arrow_forward`.
  - `bob` card: same layout with `1px` `outline-variant` border, `Sign in as bob`, `Asset TEST • Fixture #02`, trailing `surface-container-low` circle with `on-surface` `arrow_forward`.
- **Footer:** Top `1px` `outline-variant` divider; `Local Devnet Fixture` (`body-sm`) left, `2 Accounts Ready` (`label-md`, `tabular-nums`) right.

### Screen 3: `Account & History` (`account_alice`)
- **Top App Bar:** `40x40` circular avatar + `Account: <userId>` (`title-lg`); trailing `48dp` tap-target icon buttons (`refresh` and `logout` inside `40x40` `surface-container-low` circles with `1px` `outline-variant`).
- **Available Balance Card:** `rounded-lg`, `surface-container-low`, `1px` `outline-variant`, `24dp` padding; left column: `Available Balance` (`label-md`), `<balance> TEST` (`display-lg-mobile`, `tabular-nums`), `Chain ID: 31337 • Cached rows: <N>` (`body-sm`); right: `80x80` (`rounded-md`, `surface`, `1px` `outline-variant`) monochrome ledger illustration.
- **Normalize 10k Fixture Action Card:** `rounded-lg`, `surface`, `1px` `outline-variant`, `16dp` padding; outlined pill button (`memory` icon + `Normalize 10k Fixture`, `1px` `on-surface` border, min height `48dp`) + status text (`Normalized 10000 rows -> 9000 unique (displaying 500).`, `body-sm`).
- **Recent Activity Section:** Header `Recent Activity` (`title-md`) + `<N> cached` (`label-md`). Single bordered `rounded-lg` container (`1px` `outline-variant`, `surface`) with `1px` `outline-variant` dividers between virtualized `ListView.builder` rows (`16dp` padding):
  - Left: `<amount> TEST` (`title-md`, `tabular-nums`), `To <recipient> • seq #<seq> (v<version>)` (`body-sm`, `on-surface-variant`).
  - Right: Status pill (`succeeded` -> `primary` 10% tint + `primary` text; `pending`/`queued`/`unknown` -> `surface` + `1px` `outline` border; `rejected`/`failed` -> `error-container` + `on-error-container`).
- **Floating Action Button:** Bottom-right pill (`Transfer` + `send` icon, `primary` fill, `rounded-full`, subtle shadow, min height `48dp`).

### Screen 4: `Prepare & Confirm Transfer` (`prepare_confirm_transfer`)
- **Top App Bar:** Back icon button (`arrow_back`, `40x40` `surface-container-low` circle inside `48dp` target) + `Prepare & Confirm Transfer` (`title-lg`).
- **Illustration Banner:** `rounded-lg`, `surface-container-low`, `1px` `outline-variant`, `12dp` padding; `96x72` (`rounded-md`) monochrome hands/coin illustration + `EVM Fixture Transfer` (`label-md`) + `Verify recipient address, amount, and idempotency key before sending.` (`body-sm`).
- **Form Fields (`16dp` gap, `rounded-md`, `16x12dp` padding, `body-lg` `tabular-nums`):**
  1. `Recipient EVM Address` (`placeholder: 0x...`; `2px` `error` border + `error` label/helper when invalid).
  2. `Amount (TEST, max 6 decimals)` (`1px` `outline` border, `2px` `primary` on focus).
  3. `Chain ID (required: 31337)`.
- **Review Before Confirmation Card:** `rounded-lg`, `surface-container-low`, `1px` `outline-variant`, `24dp` padding; header `Review Before Confirmation` (`title-md`) + `1px` divider; key-value rows (`Amount` with integer units, `Recipient`, `Chain ID`, `Fee: 0 TEST`), bottom divider + `Idempotency Key` (`break-all`, `tabular-nums`).
- **Confirm & Send CTA:** Full-width pill (`Confirm & Send`, `rounded-full`, min height `48dp`). Disabled: `surface-container-highest` (`#E2E2E2`) + `on-surface-variant`; Enabled: `primary` (`#000000`) + `on-primary`.

---

## 3. Skeleton & Shimmer Loading Placeholders

Use a single reusable monochrome pulse/shimmer widget (`SkeletonBox` / `SkeletonShimmer`) animating smoothly (`900ms`–`1200ms` `Curves.easeInOut`, `Repeat` reverse) between `surface-container` (`#F1F1F1` light / `#201F1F` dark) and `surface-container-high` (`#EBEBEB` / `#2B2A2A`) with `1px` `outline-variant` container borders where applicable:
1. **Account Balance & Header Skeleton** (shown during `AuthLoading` / initial `HistoryLoading` when balance is null):
   - Balance card placeholder: `110x14` (`rounded-full`) label bar, `180x34` (`rounded-sm`) balance bar, `200x14` (`rounded-full`) metadata bar, and `80x80` (`rounded-md`) illustration box.
2. **History Activity Row Skeleton** (shown during initial page load or 10k worker normalization):
   - `5` stacked placeholder rows inside the `rounded-lg` `outline-variant` container: left column `96x18` amount bar + `220x14` address/seq bar; right column `76x26` (`rounded-full`) status pill skeleton.
3. **Transfer Confirmation / Reconciling Skeleton** (shown while submitting or reconciling an `unknown` intent):
   - Review card value bars (`120x14`, `160x14`) + full-width `48dp` pill CTA shimmer with accessible status label (`Submitting…` / `Reconciling…`).

---

## 4. Accessibility & Flutter Implementation Notes
- All interactive elements (`Sign in as alice/bob`, `Refresh`, `Switch account`, `Normalize 10k Fixture`, `Transfer`, `Back`, `Confirm & Send`) must have `>= 48x48dp` hit targets and explicit `Semantics` labels.
- Support `textScaler` up to `2.0x` without `RenderFlex` overflow (use `Flexible`/`Expanded`, `SingleChildScrollView`, `Wrap` or column stacking for dense key-value rows).
- Preserve all existing BLoC events/states (`AuthBloc`, `HistoryBloc`, `TransferBloc`), `bloc_concurrency`, `IndexedPriorityQueue` `RetryScheduler`, and `HistoryWorkerManager` contracts unchanged.
