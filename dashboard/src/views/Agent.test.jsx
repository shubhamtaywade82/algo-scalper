import { describe, it, expect, vi, beforeEach } from 'vitest'
import { render, screen } from '@solidjs/testing-library'
import { createSignal } from 'solid-js'
import { ROUTES, navigationConfig } from '../lib/config/routes'

const [mockStatus, setMockStatus] = createSignal(null)
const [mockError, setMockError] = createSignal(null)

vi.mock('../stores/useAgent', () => ({
  useAgent: () => ({ status: mockStatus, error: mockError })
}))

import Agent from './Agent'

const SAMPLE_STATUS = {
  engine: 'agent',
  online: true,
  age_ms: 850,
  snapshot: {
    schema: 'agent-snapshot/1',
    version: 1,
    mode: 'paper',
    run_id: '99d362a1-ba2e-4b89-9147-888f540dad1a',
    updated_at: '2026-12-01T05:36:44.652Z',
    feed_age_ms: 25,
    kill_switch: { engaged: false, reason: null },
    day_pnl: { currency: 'INR', realized_inr: -13654.05, unrealized_inr: 1648.0 },
    entry_window: { start_minute: 555, end_minute: 840 },
    underlyings: [
      { underlying: 'NIFTY', state: 'IDLE', position: null },
      {
        underlying: 'SENSEX',
        state: 'RISK_MANAGEMENT_ACTIVE',
        position: {
          option_type: 'PE',
          quantity_lots: 4,
          entry_price: 518.35,
          stop_price: 258.55,
          target_price: 775.55,
          unrealized_pnl_inr: 1648.0
        }
      }
    ]
  },
  today: {
    trades: 2,
    winners: 1,
    losers: 1,
    realized_inr: -13654.05,
    wallet: { initial_inr: 1000000.0, balance_inr: 1046380.92 },
    open_positions: [
      {
        id: 'agent:Emx496ppg1',
        symbol: 'SENSEX 03 DEC 84400 PUT',
        side: 'BUY',
        quantity: 80,
        index_key: 'SENSEX',
        direction: 'BEARISH',
        segment: 'BSE_FNO',
        paper: true,
        source: 'agent',
        entry_price: 518.35,
        ltp: 538.95,
        ltp_stale: false,
        pnl: 1648.0,
        pnl_pct: 3.97,
        hwm_pnl: 0.0,
        sl_price: 258.55,
        tp_price: 775.55,
        time_in_position_sec: 1557
      }
    ],
    closed_trades: [
      {
        id: 'agent:Emx483o1i2',
        symbol: 'NIFTY 01 DEC 25950 PUT',
        side: 'BUY',
        quantity: 520,
        index_key: 'NIFTY',
        entry_price: 76.55,
        exit_price: 83.5,
        pnl: 3465.98,
        pnl_pct: 8.71,
        exit_reason: 'TIME_STOP',
        exited_at: '2026-12-01T10:55:01+05:30'
      }
    ],
    intents: [
      { outcome: 'dropped', code: 'SLOT_BUSY', count: 141 },
      { outcome: 'accepted', code: null, count: 1 }
    ]
  },
  recent_intents: [
    {
      intent_id: 'intent-1',
      underlying: 'SENSEX',
      direction: 'BEARISH',
      strategy: 'supertrend_v1',
      confidence: 0.8,
      issued_at: '2026-12-01T11:06:06+05:30',
      outcome: 'dropped',
      code: 'SLOT_BUSY',
      detail: 'SENSEX PE side is RISK_MANAGEMENT_ACTIVE'
    }
  ]
}

describe('Agent view & routing', () => {
  beforeEach(() => {
    setMockStatus(null)
    setMockError(null)
  })

  it('registers /agent route and sidebar nav item', () => {
    expect(ROUTES.AGENT).toBe('/agent')
    const items = navigationConfig.flatMap((section) => section.items)
    expect(items.some((item) => item.href === '/agent' && item.label === 'Execution Agent')).toBe(true)
  })

  it('renders health status, wallet, and day P&L KPIs when online', () => {
    setMockStatus(SAMPLE_STATUS)
    render(() => <Agent />)

    expect(screen.getByText(/ONLINE/)).toBeTruthy()
    expect(screen.getByText(/09:15–14:00 IST/)).toBeTruthy()
    expect(screen.getByText(/10,46,381/)).toBeTruthy()
    expect(screen.getByText(/2 trades/)).toBeTruthy()
  })

  it('renders kill-switch banner when engaged', () => {
    setMockStatus({
      ...SAMPLE_STATUS,
      snapshot: { ...SAMPLE_STATUS.snapshot, kill_switch: { engaged: true, reason: 'MAX_DAILY_LOSS' } }
    })
    render(() => <Agent />)

    expect(screen.getByText(/MAX_DAILY_LOSS/)).toBeTruthy()
  })

  it('renders underlying states, open and closed trades, intent breakdown, and recent intents', () => {
    setMockStatus(SAMPLE_STATUS)
    render(() => <Agent />)

    expect(screen.getByText('RISK_MANAGEMENT_ACTIVE')).toBeTruthy()
    expect(screen.getByText('IDLE')).toBeTruthy()
    expect(screen.getByText('SENSEX 03 DEC 84400 PUT')).toBeTruthy()
    expect(screen.getByText('NIFTY 01 DEC 25950 PUT')).toBeTruthy()
    expect(screen.getByText('TIME')).toBeTruthy()
    expect(screen.getByText(/SLOT_BUSY ×141/)).toBeTruthy()
    expect(screen.getByText('SENSEX PE side is RISK_MANAGEMENT_ACTIVE')).toBeTruthy()
    expect(screen.getByText('supertrend_v1')).toBeTruthy()
  })

  it('renders offline notice when snapshot is absent', () => {
    setMockStatus({ ...SAMPLE_STATUS, online: false, snapshot: null })
    render(() => <Agent />)

    expect(screen.getByText(/OFFLINE/)).toBeTruthy()
    expect(screen.getByText(/Agent not publishing a heartbeat/)).toBeTruthy()
  })
})
