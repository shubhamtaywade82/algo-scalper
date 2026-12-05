# DASH-004: Agent trades in closed-trade filters and recent orders

## Overview
Agent (options-trading-agent) trades already appear in positions and today's totals. Two gaps remain: the closed-trade option-type and side filters ignore them, and the recent-orders list omits them.

## Problem
With `engine: agent`, closed agent trades bypass the `option_type` and `side` filters, so filtering to PUT trades shows CALL trades too. Recent orders show only Rails PositionTracker rows, so today's agent trades are invisible there.

## Scope

### In Scope
- `GET /api/positions` closed rows: `option_type` (CE/PE) and `side` (BUY/SELL) filters apply to agent rows.
- `GET /api/orders` includes agent positions (open and today's closed), merged with Rails rows, newest first, at most 10.

### Out of Scope
- Agent wallet on the Ledger page (duplicate balance to reconcile).
- Per-trade dropped-signal feed (owned by AGENT-001).
- Agent P&L in the equity curve (not requested).
- Any write path to the agent database.

## Acceptance Criteria
- **ACC-001**: `GET /api/positions?option_type=PE` returns only agent closed rows whose contract is a PUT, `option_type=CE` only CALLs.
- **ACC-002**: `GET /api/positions?side=SELL` returns no agent rows, since the agent only buys to open.
- **ACC-003**: `GET /api/orders` includes agent rows with ids prefixed `agent:`, sorted newest first, length at most 10.
