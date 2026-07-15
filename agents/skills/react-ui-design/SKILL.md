---
name: react-ui-design
description: "Use when creating, editing, refactoring, or reviewing React, Next.js, and shadcn UI components, pages, sheets, and dashboards to ensure layout, styling, and architectural consistency."
---

# React UI Design & Component Integration

## Objective

Establish a standard for frontend UI development that is aesthetically premium, consistent with the rest of the application, highly maintainable, and readable.

## Core Directives

### 1. **shadcn-first** Component Reuse

- Always check `src/components/ui/` (aliased as `@/components/ui/*`) before writing custom elements.
- Re-use basic components (e.g. `Button`, `Input`, `Sheet`, `Select`, `Card`, `Badge`, `Tabs`) to maintain interactive states (hover, focus, active, disabled) and border-radius consistency.
- Never use raw HTML input tags (e.g. `<input type="date">` or `<select>`) or raw HTML `<button>` elements with inline custom Tailwind classes when a shadcn equivalent exists.

### 2. **visual-harmony** & Themes

- Use design-tokens instead of hardcoded hex colors or arbitrary Tailwind color combinations.
- Apply common utility themes and colors:
  - Foreground description text: `text-muted-foreground`
  - Destructive action hover background: `text-destructive hover:bg-destructive/10`
  - Grid card gradients: `bg-gradient-to-t from-primary/5 to-card`
  - Soft border colors: `border-border/50` or `border-muted/50`
  - Consistent scale animation on cards: `transition-transform hover:scale-[1.02]`
  - Border hover transitions: `hover:border-primary/50 transition-all duration-300`

### 3. Next.js Routing & UI Transitions

- Always use Next.js's `useRouter` from `next/navigation` to perform client-side page routing (e.g., `router.push`).
- Avoid using raw browser history updates like `window.location.href = ...` as it causes full page reloads, breaking React state and Next.js page transitions.
- Leverage `startTransition` or `useTransition` when triggering routing changes or resource-heavy rendering updates to keep inputs and interactions highly responsive.

### 4. Shared Business Badges

- Check `src/components/shared/` before duplicating common status or role badges.
- Re-use components like `StatusBadge` in [status-badge.tsx](file:///home/oh/work/EduSchool/src/components/shared/status-badge.tsx) which serve as the single source of truth for database enum label rendering.

---

## React & Next.js Performance & Architecture Best Practices

Leverage industry standards and Vercel React Best Practices to build highly performant and predictable frontend layouts.

### 1. Calculate Derived State During Rendering

If a value or list can be computed from existing props or state, **compute it dynamically during rendering**.

- **Don't** synchronize state inside `useEffect` blocks. This triggers a redundant re-render cycle and risks state drift.
- _Example (Good)_: In [stats-grid.tsx](file:///home/oh/work/EduSchool/src/features/dashboard/components/stats-grid.tsx), `visibleCards` is computed on every render using a simple `.filter()` instead of utilizing state + `useEffect`.
- _Example (Good)_: In [reports-dashboard-cards.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/dashboard/reports-dashboard-cards.tsx), `sortedRuns` is computed directly during rendering using `.sort()`.

### 2. Never Nest Component Definitions

**Never** define a component inside the render body of another component.

- Doing so creates a new component reference on every single parent render, forcing React to fully unmount and remount it.
- _Symptoms of this bug_: Input fields lose focus on every keystroke, CSS transitions fail to run, and children's states are completely wiped out.
- _Fix_: Move the nested component to module scope (outside the parent function) and pass necessary values via standard props.

### 3. Explicit Ternary for Conditional Rendering

Use explicit ternary checks (`condition ? <Element /> : null`) instead of the `&&` short-circuit operator when evaluating numerical or empty strings.

- Using `&&` with a condition that evaluates to `0` or `NaN` (such as `{count && <Badge />}`) will output a literal `0` or `NaN` in the rendered DOM.
- _Fix_: Always use an explicit check: `{count > 0 ? <Badge /> : null}`.

### 4. Eliminate Fetch Waterfalls

- When loading independent resources (e.g., multiple lists or user metadata), trigger requests in parallel using `Promise.all()` instead of awaiting them sequentially.
- Chain nested fetches per-item inside a `Promise.all` mapping to prevent root-level rendering bottlenecks.

### 5. Re-render Optimization & Deferring Reads

- Avoid subscribing components to context or state changes if the value is only referenced inside event callbacks (e.g., dynamic buttons). Use refs to capture transient values.
- Use custom hook stabilization strategies (e.g., `useLatest` or functional setState overrides `setCount(prev => prev + 1)`) to avoid adding mutable props/functions directly to effect dependencies.

---

## Code Analysis: Dos and Don'ts

To understand the patterns expected in this repository, examine the following examples:

### GOOD PATTERNS

- **Stats Cards**: [stats-grid.tsx](file:///home/oh/work/EduSchool/src/features/dashboard/components/stats-grid.tsx)
  - Uses standard `Card` components from `@/components/ui/card`.
  - Integrates Next.js's `Link` for client-side navigation.
  - Applies standard gradients: `bg-gradient-to-t from-primary/5 to-card` and scale transition.
  - Calculates derived state (`visibleCards`) dynamically during render.
- **Complex Builder Logic**: [report-builder.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/builder/report-builder.tsx)
  - Integrates modular sheets, triggers, and saving states.
  - Employs standard `Button` variants and lucide-react loader states.
  - Uses `startTransition` to optimize routing updates.
- **Component List**: [report-sections-list.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/builder/report-sections-list.tsx)
  - Standardized use of `Badge` and `Button` variants (`ghost`, `icon`).
  - Destructive button styling aligns with semantic standards: `text-destructive hover:bg-destructive/10`.
- **Standard Sheet / Drawer**: [section-sheet.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/builder/section-sheet.tsx)
  - Structured cleanly using `SheetHeader`, `SheetDescription`, `SheetFooter`.
  - Renders forms using shadcn `Select` and `Input`.
  - Uses standard `Button` component with variant `outline` instead of custom styles.

### BAD PATTERNS

- **Custom Layout instead of Card**: [reports-dashboard-cards.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/dashboard/reports-dashboard-cards.tsx)
  - _Antipattern_: Uses custom raw `div` styled boxes with `rounded-xl border bg-card p-5 shadow-sm hover:shadow-md transition-all duration-300` instead of standard `@/components/ui/card` structures.
  - _Antipattern_: Bypasses Next.js SPA router using raw `window.location.href = ...` in `onViewDetails`.
- **Raw Form Fields & Duplicate Badge styles**: [report-run-sidebar.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/dashboard/report-run-sidebar.tsx)
  - _Antipattern_: Recreates date picking logic using a raw HTML `<input type="date">` styled manually with `border-input bg-background pl-9 pr-3 text-sm`. Should use a Popover + Calendar or a standardized Date Picker component.
  - _Antipattern_: Duplicates `StatusBadge` styling structure using custom hardcoded Tailwind mappings (`bg-emerald-500/10 text-emerald-600 border-none font-medium gap-1 text-[10px]`) instead of reusing shared components.
- **Raw HTML Controls & Layout Sediment**: [report-run-sidebar-sheet.tsx](file:///home/oh/work/EduSchool/src/features/reports/components/dashboard/report-run-sidebar-sheet.tsx)
  - _Antipattern_: Uses raw HTML `<button>` tags with inline styles like `bg-primary text-primary-foreground rounded-md hover:opacity-90 transition-opacity` instead of importing and using the `@/components/ui/button` Shadcn component.
  - _Antipattern_: Implements a custom absolute footer layout (`absolute bottom-0 left-0 right-0 px-6 py-4 border-t border-border bg-background`) instead of using `SheetFooter` or layout wrappers, leading to visual inconsistencies.

---

## Dos & Don'ts Summary

| Action                    | DO                                                                                              | DON'T                                                                                        |
| :------------------------ | :---------------------------------------------------------------------------------------------- | :------------------------------------------------------------------------------------------- |
| **Component Selection**   | Reuse shadcn components from `src/components/ui/` (e.g. `<Button>`, `<Card>`).                  | Build custom styled `div` wrappers, raw `<button>`, `<select>`, or `<input>` tags.           |
| **Date Inputs**           | Use Popover + Calendar or shadcn inputs.                                                        | Wrap raw HTML `<input type="date">` with manual tailwind classes.                            |
| **Routing**               | Use Next.js client-side `useRouter()` hook or `<Link>`.                                         | Use raw browser navigation like `window.location.href = ...`.                                |
| **Enums & Statuses**      | Reference shared components like `<StatusBadge>` from `src/components/shared/status-badge.tsx`. | Hardcode and duplicate color mappings (`bg-emerald-500/10`) for enums across feature files.  |
| **Sheet Layout**          | Utilize structure tags: `SheetHeader`, `SheetDescription`, `SheetFooter`.                       | Position custom action button footers using absolute tailwind layout rules.                  |
| **Styling Consistency**   | Use semantic color classes (e.g. `text-muted-foreground`, `text-destructive`).                  | Use magic custom colors or inline arbitrary values that deviate from the core design tokens. |
| **Derived Values**        | Compute lists and calculated variables dynamically during render.                               | Synchronize states via `useEffect` loops on state/prop change.                               |
| **Component Definitions** | Declare helper/child components at page/module level (outside parent).                          | Nest child component declarations inline inside standard parent components.                  |
| **Conditional Render**    | Use explicit ternary operators (`count > 0 ? <El /> : null`).                                   | Rely on `&&` short-circuiting with variables that can evaluate to numbers or falsy strings.  |
| **Resource Fetching**     | Launch independent fetch functions in parallel via `Promise.all()`.                             | Sequentially await unrelated server/client data requests.                                    |
