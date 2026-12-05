# AGENT-001: Dedicated Execution Agent Visibility Page

## Overview
Add a dedicated `/agent` route, sidebar navigation item, and `Agent.jsx` view in the dashboard so operators can inspect the running `options-trading-agent` in full detail on a single page.

## Problem
Currently, agent status is only shown in a narrow card inside `System -> Execution Agent` and the `ConfluenceTerminal` sidebar, with no top-level route or sidebar navigation item and no full-page layout for open positions, today's closed trades, signal rejection breakdown, and live intent feed.

## Scope

### In Scope
- Add `ROUTES.AGENT` (`/agent`) and an `Execution Agent` navigation entry in `dashboard/src/lib/config/routes.js` and `dashboard/src/components/layout/Sidebar.jsx`.
- Register `/agent` in `dashboard/src/App.jsx` using lazy-loaded `dashboard/src/views/Agent.jsx`.
- Build `dashboard/src/views/Agent.jsx` powered by `useAgent()` (`GET /api/agent/status`) showing:
  - Agent online/offline status, trading mode, active engine, run ID, heartbeat/feed freshness, entry window (IST), and kill-switch state.
  - KPI summary cards for paper wallet balance, realized day P&L (`W`/`L` record), open P&L, and net day P&L.
  - Per-underlying live FSM state cards (`IDLE`, `RISK_MANAGEMENT_ACTIVE`, etc.) with active position SL/TP/MTM.
  - Today's open agent positions (reusing `OpenPositions`) and today's closed agent trades (reusing `exitBadge` and `getLotInfo`).
  - Today's signal outcome/code breakdown pills and live recent trade intent table (`recent_intents`).
- Add Vitest unit tests in `dashboard/src/views/Agent.test.jsx` covering online/offline states, open & closed trades, intent breakdown, kill-switch visibility, and navigation config.

### Out of Scope
- Backend changes to `options-trading-agent` or `/api/agent/status` (all required fields are already served by `Api::AgentStatusesController#show`).
- Adding manual order/close/kill-switch mutation controls from the UI.

## Acceptance Criteria
- **ACC-001**: `ROUTES.AGENT` (`/agent`), the `Execution Agent` sidebar nav entry, and the `/agent` route in `App.jsx` are wired and render `Agent`.
- **ACC-002**: `Agent.jsx` displays agent health (online/offline, mode, engine, run ID, feed age, entry window, kill switch), wallet/P&L KPIs, and per-underlying FSM states from `/api/agent/status`.
- **ACC-003**: `Agent.jsx` displays today's open agent positions, today's closed agent trades with exit badges, today's signal rejection/acceptance breakdown, and the recent intents table.
- **ACC-004**: `npm --prefix dashboard test`, `npm --prefix dashboard run build`, and `kit verify` all pass.
