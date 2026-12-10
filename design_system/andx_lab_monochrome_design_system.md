---
name: "ANDX Lab Monochrome"
description: "High-contrast black and white monochrome design system with Poppins typography and editorial ink-line illustrations for the ANDX Lab Session mobile app."
---

## Overview

ANDX Lab Monochrome brings crisp editorial clarity to a local EVM lab wallet and transfer testbench. Pure paper-white surfaces, deep ink-black primary actions, and hairline structural borders keep balances, fixture normalization, and transfer confirmations effortless to scan, paired with expressive black-and-white hand-drawn ink illustrations.

## Colors

The palette is strictly monochrome: deep ink black (`#000000` / `#1C1B1B`) against crisp white (`#FFFFFF`) and subtle neutral paper tiers (`#F7F7F7`, `#EFEFEF`). Semantic error red (`#BA1A1A`) is reserved strictly for validation and destructive states.

- **Primary:** Pure ink black (`#000000`) for primary actions, active states, and high-emphasis anchors.
- **Surfaces:** Paper white (`#FFFFFF`) primary canvas with stepped neutral containers (`#F7F7F7`, `#EFEFEF`) for cards and review panels.
- **Outline:** Crisp neutral borders (`#E0E0E0` subtle, `#747878` active/focused) for flat structural separation.

```yaml
colors:
  light:
    primary: "#000000"
    on-primary: "#FFFFFF"
    primary-container: "#1C1B1B"
    on-primary-container: "#FFFFFF"
    secondary: "#5F5E5E"
    on-secondary: "#FFFFFF"
    secondary-container: "#EBEBEB"
    on-secondary-container: "#1C1B1B"
    tertiary: "#000000"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#1D1B1A"
    on-tertiary-container: "#FFFFFF"
    error: "#BA1A1A"
    on-error: "#FFFFFF"
    error-container: "#FFDAD6"
    on-error-container: "#93000A"
    background: "#FFFFFF"
    on-background: "#1C1B1B"
    surface: "#FFFFFF"
    surface-dim: "#E5E5E5"
    surface-bright: "#FFFFFF"
    surface-container-lowest: "#FFFFFF"
    surface-container-low: "#F7F7F7"
    surface-container: "#F1F1F1"
    surface-container-high: "#EBEBEB"
    surface-container-highest: "#E2E2E2"
    on-surface: "#1C1B1B"
    surface-variant: "#E5E5E5"
    on-surface-variant: "#444748"
    outline: "#747878"
    outline-variant: "#DCDCDC"
    inverse-surface: "#1C1B1B"
    inverse-on-surface: "#FFFFFF"
    inverse-primary: "#C8C6C5"
    shadow: "#000000"
    scrim: "#000000"
  dark:
    primary: "#FFFFFF"
    on-primary: "#1C1B1B"
    primary-container: "#2B2A2A"
    on-primary-container: "#FFFFFF"
    secondary: "#C9C6C5"
    on-secondary: "#1C1B1B"
    secondary-container: "#3A3939"
    on-secondary-container: "#F4F0EF"
    tertiary: "#FFFFFF"
    on-tertiary: "#1C1B1B"
    tertiary-container: "#2B2A2A"
    on-tertiary-container: "#FFFFFF"
    error: "#FFB4AB"
    on-error: "#690005"
    error-container: "#93000A"
    on-error-container: "#FFDAD6"
    background: "#141313"
    on-background: "#E5E2E1"
    surface: "#141313"
    surface-dim: "#141313"
    surface-bright: "#3A3939"
    surface-container-lowest: "#0E0E0E"
    surface-container-low: "#1C1B1B"
    surface-container: "#201F1F"
    surface-container-high: "#2B2A2A"
    surface-container-highest: "#353434"
    on-surface: "#E5E2E1"
    surface-variant: "#444748"
    on-surface-variant: "#C4C7C7"
    outline: "#8E9192"
    outline-variant: "#444748"
    inverse-surface: "#E5E2E1"
    inverse-on-surface: "#1C1B1B"
    inverse-primary: "#5F5E5E"
    shadow: "#000000"
    scrim: "#000000"
```

## Typography

**Poppins** is used across the entire application for display, headlines, body copy, labels, and tabular numeric figures (`tabular-nums` for balances, addresses, chain IDs, and idempotency keys).

```yaml
typography:
  display-lg:
    fontFamily: "Poppins"
    fontSize: 40px
    fontWeight: 700
    lineHeight: 46px
    letterSpacing: -0.75px
  display-lg-mobile:
    fontFamily: "Poppins"
    fontSize: 30px
    fontWeight: 700
    lineHeight: 36px
    letterSpacing: -0.5px
  headline-lg:
    fontFamily: "Poppins"
    fontSize: 28px
    fontWeight: 600
    lineHeight: 34px
    letterSpacing: -0.4px
  headline-md:
    fontFamily: "Poppins"
    fontSize: 22px
    fontWeight: 600
    lineHeight: 28px
    letterSpacing: -0.25px
  title-lg:
    fontFamily: "Poppins"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.1px
  title-md:
    fontFamily: "Poppins"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Poppins"
    fontSize: 15px
    fontWeight: 400
    lineHeight: 22px
    letterSpacing: 0px
  body-md:
    fontFamily: "Poppins"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  body-sm:
    fontFamily: "Poppins"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 18px
    letterSpacing: 0.1px
  label-lg:
    fontFamily: "Poppins"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.1px
  label-md:
    fontFamily: "Poppins"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0.2px
  label-sm:
    fontFamily: "Poppins"
    fontSize: 11px
    fontWeight: 500
    lineHeight: 14px
    letterSpacing: 0.25px
```

## Layout & Spacing

Mobile-first single-column fluid layout (`390px` viewport) built on a strict `4px` / `8px` spacing grid with generous `20px`–`24px` page margins and `12px`–`16px` vertical gaps between cards and form fields.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 24px
  section: 32px
  page-margin: 20px
```

## Elevation & Depth

Flat monochrome hierarchy using tonal surface shifts (`surface` -> `surface-container-low` -> `surface-container`) paired with crisp `1px` `outline-variant` hairline borders. Avoid heavy drop shadows; reserve subtle lift only for the floating `Transfer` action button.

## Shapes

Clean modern pill buttons and softly rounded cards (`16px` cards, `12px` inputs, `9999px` pill buttons and status badges).

```yaml
rounded:
  sm: 8px
  DEFAULT: 12px
  md: 12px
  lg: 16px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Crisp, immediate feedback for taps and state changes (`100ms` ease-out) with smooth deceleration (`250ms`) for screen transitions.

```yaml
motion:
  state-change:
    duration: 100ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 250ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
```

## Voice & Content Strategy

Direct, technical, and transparent. Use exact domain terminology (`ANDX Lab Session`, `chainId 31337`, `TEST`, `alice`, `bob`, `Normalize 10k Fixture`, `Idempotency Key`) with sentence case for descriptions and concise verb-first labels (`Sign in as alice`, `Confirm & Send`, `Transfer`).

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Input Field** → `@components/input-field.html` — `input-field-text`, `input-field-icon`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
