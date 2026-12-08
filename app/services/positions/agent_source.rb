# frozen_string_literal: true

module Positions
  # Presents options-trading-agent's paper positions in the same shapes the dashboard already renders for
  # PositionTracker, so one Positions/Today view covers the whole system. Display only: reads, never writes.
  module AgentSource
    module_function

    SOURCE = 'agent'
    LAST_PNL_TTL = 1.day

    def enabled?
      TradeIntents::Forwarder.agent_engine?
    end

    # @return [Array<Hash>] open agent positions; live pnl comes from the agent heartbeat
    def open_positions(snapshot = TradeIntents::AgentSnapshot.read)
      guarded([]) do
        rows = AgentPosition.open_now.order(:opened_at).to_a
        details = AgentPosition.entry_details(rows.map(&:position_id))
        rows.map { |row| open_hash(row, details[row.position_id], snapshot) }
      end
    end

    # @return [Array<Hash>] agent positions closed on +date+, newest first
    def closed_positions(date)
      guarded([]) do
        rows = AgentPosition.closed_on(date).order(closed_at: :desc).to_a
        details = AgentPosition.entry_details(rows.map(&:position_id))
        rows.map { |row| closed_hash(row, details[row.position_id]) }
      end
    end

    # @return [Array<String>] ISO dates (IST) on which the agent closed a position, newest first
    def closed_dates
      guarded([]) do
        AgentPosition.where(status: 'CLOSED').distinct
                     .order(Arel.sql("(closed_at AT TIME ZONE 'Asia/Kolkata')::date DESC")).limit(90)
                     .pluck(Arel.sql("(closed_at AT TIME ZONE 'Asia/Kolkata')::date")).map(&:to_s)
      end
    end

    # @return [Hash, nil] drawer payload for one agent position, nil when the agent has no such position
    def detail(position_id, snapshot = TradeIntents::AgentSnapshot.read)
      guarded(nil) do
        row = AgentPosition.find_by(position_id: position_id)
        next unless row

        info = AgentPosition.entry_details([position_id])[position_id]
        base = row.status == 'OPEN' ? open_hash(row, info, snapshot) : closed_hash(row, info)
        base.merge(entry_context: entry_context(row, info), exit_block: exit_block(base), trailing_state: nil)
      end
    end

    # @return [Array<Hash>] today's agent positions, open or closed, newest first, in the orders list shape
    def recent_orders(limit)
      return [] unless enabled?

      rows = open_positions + closed_positions(Time.zone.today)
      rows.map { |p| p.merge(status: p[:exited_at] ? 'exited' : 'active') }
          .sort_by { |p| p[:created_at] }.reverse.first(limit)
    end

    # Adds agent trades to a PositionTracker stats hash (PositionTracker.paper_trading_stats_with_pct).
    def merge_stats(stats, date, snapshot = TradeIntents::AgentSnapshot.read)
      return stats unless enabled?

      closed = closed_positions(date)
      opened = open_positions(snapshot)
      realized = stats[:realized_pnl_rupees] + closed.sum { |p| p[:pnl] }
      unrealized = stats[:unrealized_pnl_rupees] + opened.sum { |p| p[:pnl] }
      winners = stats[:winners] + closed.count { |p| p[:pnl].positive? }
      losers = stats[:losers] + closed.count { |p| p[:pnl].negative? }
      trades = stats[:total_trades] + closed.size

      stats.merge(
        total_trades: trades, winners: winners, losers: losers, win_rate: percent(winners, trades),
        active_positions: stats[:active_positions] + opened.size,
        realized_pnl_rupees: realized.round(2), unrealized_pnl_rupees: unrealized.round(2),
        total_pnl_rupees: (realized + unrealized).round(2),
        **pnl_pcts(realized, unrealized)
      )
    end

    def wallet
      guarded(nil) { { initial_inr: AgentPosition.wallet_initial_inr, balance_inr: AgentPosition.wallet_balance_inr } }
    end

    def open_hash(row, details, snapshot)
      live = live_position(snapshot, row.underlying)
      pnl = open_pnl(row.position_id, live)
      qty = row.quantity.to_i
      entry = row.average_price.to_f

      base_hash(row, details).merge(
        entry_price: entry.round(2), ltp: (entry + (qty.positive? ? pnl / qty : 0)).round(2), ltp_stale: live.nil?,
        pnl: pnl.round(2), pnl_pct: pct(pnl, entry * qty), hwm_pnl: 0.0,
        sl_price: row.stop_loss_price.to_f, tp_price: row.target_price.to_f,
        entry_strategy: details&.dig('strategy'),
        time_in_position_sec: (Time.current - row.opened_at).to_i
      )
    end

    def closed_hash(row, details)
      pnl = row.realized_pnl_inr.to_f
      entry = row.average_price.to_f

      base_hash(row, details).merge(
        entry_price: entry.round(2), exit_price: row.exit_price.to_f.round(2), pnl: pnl.round(2),
        pnl_pct: pct(pnl, entry * row.quantity.to_i), hwm_pnl: 0.0, exit_reason: row.exit_reason,
        exit_path: nil, exit_classification: nil, exited_at: row.closed_at&.iso8601
      )
    end

    def base_hash(row, details)
      {
        id: "agent:#{row.position_id}", order_no: row.position_id, symbol: details&.dig('contract') || row.position_id,
        side: 'BUY', quantity: row.quantity.to_i, index_key: row.underlying, direction: details&.dig('direction'),
        option_type: details&.dig('optionType'),
        segment: row.exchange_segment, paper: true, source: SOURCE,
        sl_price: row.stop_loss_price.to_f, tp_price: row.target_price.to_f, created_at: row.opened_at.iso8601
      }
    end

    def entry_context(row, info)
      { expiry_date: (info&.dig('expiry') || row.expiry)&.to_s, alpha_source: info&.dig('strategy'),
        entry_path: info&.dig('posture'), dte_at_entry: info&.dig('daysToExpiry') }
    end

    def exit_block(base)
      base[:exit_reason] && { exit_reason: base[:exit_reason], exited_at: base[:exited_at] }
    end

    # The heartbeat has a 10 s TTL and drops the position when the agent stalls or is halted, while the DB row
    # stays OPEN. Reporting 0 there blanked the whole portfolio, so show the last pnl seen, flagged ltp_stale.
    def open_pnl(position_id, live)
      key = "agent_source:last_pnl:#{position_id}"
      return Rails.cache.read(key).to_f unless live

      pnl = live['unrealized_pnl_inr'].to_f
      Rails.cache.write(key, pnl, expires_in: LAST_PNL_TTL)
      pnl
    end

    def live_position(snapshot, underlying)
      snapshot&.dig('underlyings')&.find { |u| u['underlying'] == underlying }&.dig('position')
    end

    # The agent wallet is the only capital in play when engine=agent, so it is the pct denominator.
    def pnl_pcts(realized, unrealized)
      capital = AgentPosition.wallet_initial_inr
      {
        realized_pnl_pct: pct(realized, capital), unrealized_pnl_pct: pct(unrealized, capital),
        total_pnl_pct: pct(realized + unrealized, capital)
      }
    rescue ActiveRecord::ActiveRecordError, PG::Error
      {}
    end

    def pct(value, base)
      base.to_f.positive? ? (value / base * 100.0).round(2) : 0.0
    end

    def percent(part, whole)
      whole.positive? ? (part.to_f / whole * 100.0).round(2) : 0.0
    end

    # A dead agent database must not take the dashboard down with it.
    def guarded(fallback)
      yield
    rescue ActiveRecord::ActiveRecordError, PG::Error => e
      Rails.logger.warn("[Positions::AgentSource] agent database unreadable: #{e.class} - #{e.message}")
      fallback
    end
  end
end
