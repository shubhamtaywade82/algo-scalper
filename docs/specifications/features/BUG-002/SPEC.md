# BUG-002: Fix Session Runtime Bugs Across Intent Forwarding, Feed LTT, Dynamic Config, Strategy Runs, and Chain Watch

## Overview
Fix five runtime defects observed during the 2026-12-07 trading session that cause excessive dropped `TradeIntent` churn, bogus 57-year stale tick lag warnings (`ltt = 0`), blind and redundant `DynamicConfigAgent` patches, leaked unstopped `Strategies::Run` rows, and WebSocket subscribe/unsubscribe thrashing in `Options::ChainWatchService`.

## Problem
1. **Intent forwarding churn (`TradeIntents::Forwarder` & `Strategies::Manager`):** 348 of 349 `TradeIntent` rows were dropped today—including 126 `BANKNIFTY` intents (`UNKNOWN_UNDERLYING`) because `Strategies::Manager#attempt_entry` calls `forward_to_agent` before `Signal::ExpiryGate.beyond_entry_window?` and `TradeIntents::Forwarder#agent_refusal` ignores `AgentSnapshot['underlyings']`, plus 116 `SLOT_BUSY` / `SIDE_POSITION_LIMIT` drops because `agent_refusal` only checks opposite-side positions rather than same-side open positions.
2. **Pre-market `ltt = 0` timestamp poisoning (`DhanFeed`):** When an untraded/pre-market packet arrives with `event.ltt <= 0`, `agent/src/dhan/feed.ts#handlePacket` computes `dhanEpochSecondsToMs(0)` (~1970), sets `lastReceived` to `0` (`ageMs` ~1.79e12 ms), and trips the one-shot `warnedLateLtt` flag for the entire session.
3. **Blind & redundant `DynamicConfigAgent` updates:** `Ai::DynamicConfig::ContextBuilder#risk_snapshot` queries `PositionTracker.exited` (always empty in `engine: agent` mode), hiding today's `-24,870.41 INR` realized loss and 4 consecutive losses (`stressed = false`). Meanwhile `Ai::DynamicConfig::ResultParser#valid_suggestion?` does not filter out no-op suggestions matching the authoritative `current_config`, and `Ai::DynamicConfig::PromptBuilder` gives a concrete `0.25 -> 0.18` example that `llama3.2:3b` echoes verbatim every 15 minutes.
4. **Leaked `Strategies::Run` rows:** `Strategies::Manager#start` creates new `Strategies::Run` records on startup without closing unstopped (`stopped_at: nil`) runs left behind by prior restarts/crashes (1,221 stale active runs accumulated).
5. **WebSocket midpoint jitter (`Options::ChainWatchService`):** `ChainWatchService#run_loop` shifts the ATM strike whenever spot crosses the exact `0.5 * increment` midpoint every `1s`, repeatedly subscribing/unsubscribing 2 boundary strikes (527 times today) and triggering stale tick pruning and cache misses.

## Reuse Decisions
| Capability | Decision | Evidence |
|---|---|---|
| Agent runtime state & supported underlyings check | reuse | `app/services/trade_intents/agent_snapshot.rb:6-27`, `app/services/trade_intents/forwarder.rb:61-84` |
| Strategy expiry window gating | compose | `app/services/strategies/manager.rb:332-336`, `app/services/signal/expiry_gate.rb` |
| Strategy run lifecycle tracking | extend | `app/services/strategies/manager.rb:33-48`, `app/models/strategies/run.rb` |
| Dhan WebSocket packet ingestion & LTT clock guard | extend | `agent/src/dhan/feed.ts:289-327` |
| Agent paper positions read-only model for risk snapshot | reuse | `app/models/agent_position.rb:5-16`, `app/services/ai/dynamic_config/context_builder.rb:88-100` |
| Dynamic config parameter validation & prompt | extend | `app/services/ai/dynamic_config/result_parser.rb:110-155`, `app/services/ai/dynamic_config/prompt_builder.rb:83-100` |
| Option chain ATM strike resolution & subscription management | extend | `app/services/options/chain_watch_service.rb:60-145` |

## Scope

### In Scope
- `TradeIntents::Forwarder#agent_refusal` rejects underlyings absent from `snapshot['underlyings']` (when present) and rejects when the agent already holds any position on the same option side (`CE` for `BULLISH`, `PE` for `BEARISH`).
- `Strategies::Manager#attempt_entry` checks `Signal::ExpiryGate.beyond_entry_window?` before `forward_to_agent`.
- `Strategies::Manager#start` closes any stale `Strategies::Run.where(stopped_at: nil)` rows with `stop_reason: 'unclean_shutdown'` before starting the control loop.
- `DhanFeed#handlePacket` in `agent/src/dhan/feed.ts` ignores `event.ltt <= 0` for exchange-lag tracking (`ltt` falls back to `receivedAt`, `warnedLateLtt` is not tripped).
- `Ai::DynamicConfig::ContextBuilder#risk_snapshot` reads today's closed `AgentPosition` rows when `TradeIntents::Forwarder.agent_engine?` is true.
- `Ai::DynamicConfig::ResultParser#valid_suggestion?` rejects no-op changes where `suggested` equals `current_config` value, and `Ai::DynamicConfig::PromptBuilder` avoids a fixed `0.25 -> 0.18` numeric example matching live config.
- `Options::ChainWatchService#run_loop` applies ATM strike hysteresis (`0.75 * increment` threshold from `@sticky_atm`) and passes `atm:` into `resolve_atm_legs`.

### Out of Scope
- Changing agent strategy entry/exit rules, daily loss limits, or `Reports::MarketBrief::AiResponseValidator` thresholds.
- Modifying `config/puma.rb` log rotation or deleting existing log files.
- Refactoring unrelated strategy runners or live order gateways.

## Acceptance Criteria
- **ACC-001**: `TradeIntents::Forwarder.forward` returns `agent_unsupported_underlying` when `snapshot['underlyings']` does not include the requested underlying, returns `agent_holds_same_side` when the agent already holds the same option side (`CE` for `BULLISH`, `PE` for `BEARISH`) on that underlying, and `Strategies::Manager#attempt_entry` blocks via `expiry_beyond_entry_window` before forwarding when expiry is beyond the window.
- **ACC-002**: `Strategies::Manager#start` updates any pre-existing `Strategies::Run.where(stopped_at: nil)` rows to `stopped_at` set and `stop_reason: 'unclean_shutdown'`.
- **ACC-003**: `DhanFeed` treats `event.ltt <= 0` as missing exchange trade time: `ageMs` reflects receipt time (`now - receivedAt`), `tick.ltt` equals `receivedAt`, and `warnedLateLtt` is not set by `ltt = 0` packets (while real positive delayed `ltt` values still warn once).
- **ACC-004**: `Ai::DynamicConfig::ContextBuilder#risk_snapshot` computes `today_realized_pnl_rupees` and `recent_consecutive_losses` from `AgentPosition.closed_on(Time.zone.today)` when `TradeIntents::Forwarder.agent_engine?` is true, and `Ai::DynamicConfig::ResultParser` drops no-op suggestions whose `suggested` value equals `current_config`.
- **ACC-005**: `Options::ChainWatchService` keeps `@sticky_atm` unchanged when spot moves less than `0.75 * increment` from `@sticky_atm`, shifts only at or beyond `0.75 * increment`, and leaves `resolve_atm_legs(spot:, expiry:)` default behavior intact when `atm:` is omitted.
