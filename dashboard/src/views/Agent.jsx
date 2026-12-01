import { For, Show } from 'solid-js'
import { useAgent } from '../stores/useAgent'
import OpenPositions from '../components/OpenPositions'
import Badge from '../components/ui/Badge'
import { Table, TableHeader, TableBody, TableRow, TableHead, TableCell } from '../components/ui/Table'
import { exitBadge } from '../lib/exitBadge'
import { getLotInfo } from '../lib/lots'

const STATE_TONE = {
  IDLE: 'text-gray-400 bg-white/5 border-white/10',
  HALTED: 'text-rose-400 bg-rose-500/10 border-rose-500/30',
  POSITION_OPEN: 'text-emerald-400 bg-emerald-500/10 border-emerald-500/30',
  RISK_MANAGEMENT_ACTIVE: 'text-emerald-400 bg-emerald-500/10 border-emerald-500/30'
}
const OUTCOME_TONE = {
  accepted: 'text-emerald-400 bg-emerald-500/10 border-emerald-500/30',
  dropped: 'text-amber-400 bg-amber-500/10 border-amber-500/30',
  expired: 'text-gray-400 bg-white/5 border-white/10',
  unanswered: 'text-rose-400 bg-rose-500/10 border-rose-500/30'
}

const formatInr = (n) => (Number.isFinite(Number(n)) ? `₹${Math.round(Number(n)).toLocaleString('en-IN')}` : '—')
const formatSignedInr = (n) => (Number.isFinite(Number(n)) ? `${n >= 0 ? '+' : '−'}₹${Math.abs(Math.round(n)).toLocaleString('en-IN')}` : '—')
const formatPrice = (n) => (Number.isFinite(Number(n)) ? Number(n).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : '—')
const pnlTone = (n) => (Number(n) >= 0 ? 'text-emerald-400' : 'text-rose-400')
const hhmm = (minute) => `${String(Math.floor(minute / 60)).padStart(2, '0')}:${String(minute % 60).padStart(2, '0')}`
const formatIst = (iso) => (iso ? new Date(iso).toLocaleTimeString('en-IN', { timeZone: 'Asia/Kolkata', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false }) : '—')

function StatusHeader(props) {
  const s = () => props.status
  const snap = () => s()?.snapshot
  return (
    <div class="glass rounded-2xl p-4 border border-white/5 flex flex-wrap items-center justify-between gap-3">
      <div class="flex items-center gap-3">
        <span class={`w-2.5 h-2.5 rounded-full ${s()?.online ? 'bg-emerald-400 animate-pulse' : 'bg-rose-400'}`} />
        <div>
          <h1 class="text-sm font-black uppercase tracking-wider text-white">Execution Agent</h1>
          <div class="text-[11px] text-gray-400 flex flex-wrap gap-2 mt-0.5">
            <span class={`font-bold ${s()?.online ? 'text-emerald-400' : 'text-rose-400'}`}>{s()?.online ? 'ONLINE' : 'OFFLINE'}</span>
            <span>· {snap()?.mode?.toUpperCase() || '--'}</span>
            <span>· engine {s()?.engine || '--'}</span>
            <Show when={snap()?.entry_window}>
              <span>· Window {hhmm(snap().entry_window.start_minute)}–{hhmm(snap().entry_window.end_minute)} IST</span>
            </Show>
          </div>
        </div>
      </div>
      <div class="text-[11px] text-gray-400 tabular-nums flex gap-4">
        <span>Feed {snap()?.feed_age_ms == null ? 'no ticks' : `${(snap().feed_age_ms / 1000).toFixed(1)}s`}</span>
        <Show when={snap()?.run_id}><span title={snap().run_id}>Run {snap().run_id.slice(0, 8)}</span></Show>
      </div>
    </div>
  )
}

function KpiRow(props) {
  const snap = () => props.status?.snapshot
  const today = () => props.status?.today
  const realized = () => snap()?.day_pnl?.realized_inr ?? today()?.realized_inr ?? 0
  const unrealized = () => snap()?.day_pnl?.unrealized_inr ?? 0
  const wallet = () => today()?.wallet

  return (
    <div class="grid grid-cols-2 lg:grid-cols-4 gap-4 tabular-nums">
      <div class="glass rounded-2xl p-4 border border-white/5">
        <div class="text-[10px] font-black uppercase tracking-widest text-gray-500">Paper Wallet</div>
        <div class="text-xl font-black text-white mt-1">{wallet() ? formatInr(wallet().balance_inr) : '—'}</div>
        <Show when={wallet()}><div class="text-[11px] text-gray-400 mt-1">Initial {formatInr(wallet().initial_inr)}</div></Show>
      </div>
      <div class="glass rounded-2xl p-4 border border-white/5">
        <div class="text-[10px] font-black uppercase tracking-widest text-gray-500">Net Day P&amp;L</div>
        <div class={`text-xl font-black mt-1 ${pnlTone(realized() + unrealized())}`}>{formatSignedInr(realized() + unrealized())}</div>
        <div class="text-[11px] text-gray-400 mt-1">Realized + Open</div>
      </div>
      <div class="glass rounded-2xl p-4 border border-white/5">
        <div class="text-[10px] font-black uppercase tracking-widest text-gray-500">Realized P&amp;L</div>
        <div class={`text-xl font-black mt-1 ${pnlTone(realized())}`}>{formatSignedInr(realized())}</div>
        <Show when={today()}><div class="text-[11px] text-gray-400 mt-1">{today().trades} trades · {today().winners}W {today().losers}L</div></Show>
      </div>
      <div class="glass rounded-2xl p-4 border border-white/5">
        <div class="text-[10px] font-black uppercase tracking-widest text-gray-500">Open P&amp;L</div>
        <div class={`text-xl font-black mt-1 ${pnlTone(unrealized())}`}>{formatSignedInr(unrealized())}</div>
        <div class="text-[11px] text-gray-400 mt-1">{today()?.open_positions?.length ?? 0} open</div>
      </div>
    </div>
  )
}

function UnderlyingGrid(props) {
  return (
    <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
      <For each={props.items || []}>{(u) => (
        <div class="glass rounded-2xl p-4 border border-white/5 flex items-center justify-between gap-4 tabular-nums">
          <div>
            <div class="text-xs font-black text-white uppercase tracking-wider">{u.underlying}</div>
            <Show when={u.position} fallback={<div class="text-[11px] text-gray-500 mt-1">No active position</div>}>
              <div class="text-[11px] text-gray-300 mt-1">
                {u.position.option_type} ×{u.position.quantity_lots} @ {formatPrice(u.position.entry_price)}
                <span class="text-rose-400 ml-2">SL {formatPrice(u.position.stop_price)}</span>
                <span class="text-emerald-400 ml-2">TP {formatPrice(u.position.target_price)}</span>
              </div>
            </Show>
          </div>
          <div class="text-right">
            <span class={`text-[9px] font-black uppercase px-2 py-1 rounded-md border ${STATE_TONE[u.state] || 'text-amber-400 bg-amber-500/10 border-amber-500/30'}`}>{u.state}</span>
            <Show when={u.position}>
              <div class={`text-xs font-black mt-1.5 ${pnlTone(u.position.unrealized_pnl_inr ?? 0)}`}>{formatSignedInr(u.position.unrealized_pnl_inr)}</div>
            </Show>
          </div>
        </div>
      )}</For>
    </div>
  )
}

function ClosedTradeRow(props) {
  const c = () => props.trade
  const badge = () => exitBadge(c())
  const lots = () => getLotInfo(c().symbol, c().quantity)
  return (
    <TableRow>
      <TableCell class="py-2.5 px-3 font-bold text-white">{c().symbol}</TableCell>
      <TableCell class="py-2.5 px-3 text-right text-gray-300">{c().quantity}{lots().hasLots ? ` (${lots().lots}L)` : ''}</TableCell>
      <TableCell class="py-2.5 px-3 text-right text-gray-400">{formatPrice(c().entry_price)}</TableCell>
      <TableCell class="py-2.5 px-3 text-right text-gray-200">{formatPrice(c().exit_price)}</TableCell>
      <TableCell class={`py-2.5 px-3 text-right font-black ${pnlTone(c().pnl)}`}>{formatSignedInr(c().pnl)}</TableCell>
      <TableCell class="py-2.5 px-3 text-center"><Badge variant="outline" class={`text-[9px] ${badge().cls}`}>{badge().label}</Badge></TableCell>
      <TableCell class="py-2.5 px-3 text-right text-gray-400 text-[11px]">{formatIst(c().exited_at)}</TableCell>
    </TableRow>
  )
}

function ClosedTradesTable(props) {
  const trades = () => props.trades || []
  return (
    <div class="glass rounded-2xl p-4 border border-white/5">
      <h2 class="text-xs font-black uppercase tracking-wider text-gray-300 mb-3">Closed Trades Today ({trades().length})</h2>
      <Show when={trades().length > 0} fallback={<div class="py-6 text-center text-xs text-gray-500">No closed agent trades today.</div>}>
        <div class="overflow-x-auto">
          <Table>
            <TableHeader>
              <TableRow class="text-[9px] uppercase tracking-widest border-b border-white/5 text-gray-500">
                <TableHead class="text-left py-2 px-3">Asset</TableHead><TableHead class="text-right py-2 px-3">Qty</TableHead>
                <TableHead class="text-right py-2 px-3">Entry</TableHead><TableHead class="text-right py-2 px-3">Exit</TableHead>
                <TableHead class="text-right py-2 px-3">Net P&amp;L</TableHead><TableHead class="text-center py-2 px-3">Reason</TableHead>
                <TableHead class="text-right py-2 px-3">Time</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody class="divide-y divide-white/5 text-xs tabular-nums">
              <For each={trades()}>{(c) => <ClosedTradeRow trade={c} />}</For>
            </TableBody>
          </Table>
        </div>
      </Show>
    </div>
  )
}

function IntentRow(props) {
  const i = () => props.intent
  return (
    <div class="py-2 flex flex-wrap items-center justify-between gap-2">
      <div class="flex items-center gap-2 min-w-0">
        <span class="text-gray-500 font-mono text-[11px]">{formatIst(i().issued_at)}</span>
        <span class="font-black text-white">{i().underlying}</span>
        <span class={i().direction === 'BULLISH' ? 'text-emerald-400 font-bold' : 'text-rose-400 font-bold'}>{i().direction === 'BULLISH' ? 'CE' : 'PE'}</span>
        <span class="text-gray-400">{i().strategy}</span>
      </div>
      <span class={`text-[10px] font-black px-2 py-0.5 rounded border ${OUTCOME_TONE[i().outcome] || 'text-sky-400 border-sky-500/30'}`}>{i().code || i().outcome}</span>
      <Show when={i().detail}><div class="w-full text-[11px] text-gray-400 truncate" title={i().detail}>{i().detail}</div></Show>
    </div>
  )
}

function IntentsPanel(props) {
  const breakdown = () => props.breakdown || []
  const intents = () => props.intents || []
  return (
    <div class="glass rounded-2xl p-4 border border-white/5 space-y-3">
      <div class="flex flex-wrap items-center justify-between gap-2">
        <h2 class="text-xs font-black uppercase tracking-wider text-gray-300">Signal Intents &amp; Rejections</h2>
        <div class="flex flex-wrap gap-1.5">
          <For each={breakdown()}>{(item) => (
            <span class={`text-[10px] font-bold px-2 py-0.5 rounded-full border ${OUTCOME_TONE[item.outcome] || 'text-sky-400 bg-sky-500/10 border-sky-500/30'}`}>
              {item.code || item.outcome} ×{item.count}
            </span>
          )}</For>
        </div>
      </div>
      <Show when={intents().length > 0} fallback={<div class="py-4 text-center text-xs text-gray-500">No recent intents recorded.</div>}>
        <div class="divide-y divide-white/5 text-xs tabular-nums">
          <For each={intents()}>{(i) => <IntentRow intent={i} />}</For>
        </div>
      </Show>
    </div>
  )
}

export default function Agent() {
  const { status, error } = useAgent()

  return (
    <div class="space-y-6">
      <Show when={error()}><div class="rounded-xl border border-rose-500/30 bg-rose-500/10 px-4 py-3 text-xs text-rose-300">{error()}</div></Show>
      <Show when={status()} fallback={<div class="glass rounded-2xl p-6 text-xs text-gray-400">Connecting to agent status…</div>}>
        <StatusHeader status={status()} />
        <Show when={!status().snapshot}>
          <div class="rounded-xl border border-rose-500/30 bg-rose-500/10 px-4 py-3 text-xs font-bold text-rose-300">
            Agent not publishing a heartbeat{status().engine === 'agent' ? ' — forwarded signals will expire unanswered.' : '.'}
          </div>
        </Show>
        <Show when={status().snapshot?.kill_switch?.engaged}>
          <div class="rounded-xl border border-rose-500/40 bg-rose-500/15 px-4 py-3 text-xs font-black uppercase tracking-wider text-rose-300">
            KILL SWITCH ENGAGED: {status().snapshot.kill_switch.reason || 'HALTED'}
          </div>
        </Show>
        <KpiRow status={status()} />
        <Show when={status().snapshot?.underlyings?.length}><UnderlyingGrid items={status().snapshot.underlyings} /></Show>
        <div class="glass rounded-2xl p-4 border border-white/5">
          <h2 class="text-xs font-black uppercase tracking-wider text-gray-300 mb-3">Open Positions ({status().today?.open_positions?.length ?? 0})</h2>
          <OpenPositions positions={status().today?.open_positions || []} />
        </div>
        <ClosedTradesTable trades={status().today?.closed_trades} />
        <IntentsPanel breakdown={status().today?.intents} intents={status().recent_intents} />
      </Show>
    </div>
  )
}
