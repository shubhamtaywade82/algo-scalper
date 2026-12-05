# frozen_string_literal: true

module Api
  # Dashboard view of options-trading-agent: its heartbeat snapshot plus the latest intents and their outcomes.
  class AgentStatusesController < ApplicationController
    include Api::TokenAuthenticatable

    before_action :authenticate_dashboard_token!

    RECENT_INTENTS = 15
    RECENT_TRADES = 10

    def show
      snapshot = TradeIntents::AgentSnapshot.read
      age_ms = snapshot && TradeIntents::AgentSnapshot.age_ms(snapshot)

      render json: {
        engine: TradeIntents::Forwarder.agent_engine? ? 'agent' : 'rails',
        online: age_ms.present? && age_ms < TradeIntents::AgentSnapshot::STALE_AFTER_MS,
        age_ms: age_ms,
        snapshot: snapshot,
        today: today_summary(snapshot),
        recent_intents: TradeIntent.order(id: :desc).limit(RECENT_INTENTS).map { |intent| serialize(intent) }
      }
    end

    private

    # What the agent did today: trades booked, wallet, and why signals were turned away.
    def today_summary(snapshot)
      closed = Positions::AgentSource.closed_positions(Time.zone.today)
      {
        trades: closed.size, winners: closed.count { |p| p[:pnl].positive? }, losers: closed.count { |p| p[:pnl].negative? },
        realized_inr: closed.sum { |p| p[:pnl] }.round(2), closed_trades: closed.first(RECENT_TRADES),
        open_positions: Positions::AgentSource.open_positions(snapshot),
        wallet: Positions::AgentSource.wallet, intents: intent_breakdown
      }
    end

    def intent_breakdown
      TradeIntent.where(created_at: Time.zone.today.all_day).group(:outcome, :outcome_code).count
                 .map { |(outcome, code), count| { outcome: outcome || 'pending', code: code, count: count } }
                 .sort_by { |row| -row[:count] }
    end

    def serialize(intent)
      {
        intent_id: intent.intent_id, underlying: intent.underlying, direction: intent.direction,
        strategy: intent.source_strategy, confidence: intent.confidence.to_f, issued_at: intent.created_at.iso8601,
        outcome: intent.display_outcome, code: intent.outcome_code, detail: intent.outcome_detail
      }
    end
  end
end
