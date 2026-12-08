# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Positions::AgentSource do
  let(:opened_at) { Time.zone.parse('2026-12-01 10:55:22') }
  let(:row) do
    Struct.new(:position_id, :underlying, :quantity, :average_price, :stop_loss_price, :target_price, :exchange_segment,
               :opened_at, :closed_at, :exit_price, :exit_reason, :realized_pnl_inr, keyword_init: true)
          .new(position_id: 'P1', underlying: 'SENSEX', quantity: 80, average_price: 500, stop_loss_price: 250,
               target_price: 750, exchange_segment: 'BSE_FNO', opened_at: opened_at, closed_at: opened_at + 30.minutes,
               exit_price: 450, exit_reason: 'TIME_STOP', realized_pnl_inr: -4000)
  end
  let(:details) { { 'contract' => 'SENSEX 03 DEC 84400 PUT', 'direction' => 'BEARISH', 'strategy' => 'rails:supertrend_v1' } }

  it 'takes live pnl and ltp for an open position from the agent heartbeat' do
    snapshot = { 'underlyings' => [{ 'underlying' => 'SENSEX', 'position' => { 'unrealized_pnl_inr' => -800 } }] }

    result = described_class.open_hash(row, details, snapshot)

    expect(result).to include(id: 'agent:P1', source: 'agent', symbol: 'SENSEX 03 DEC 84400 PUT', pnl: -800.0,
                              ltp: 490.0, ltp_stale: false, sl_price: 250.0, tp_price: 750.0)
  end

  it 'marks an open position stale when the heartbeat has no matching position' do
    result = described_class.open_hash(row, details, nil)

    expect(result).to include(pnl: 0.0, ltp_stale: true)
  end

  it 'keeps the last live pnl when the heartbeat lapses' do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    live = { 'underlyings' => [{ 'underlying' => 'SENSEX', 'position' => { 'unrealized_pnl_inr' => -800 } }] }
    described_class.open_hash(row, details, live)

    result = described_class.open_hash(row, details, nil)

    expect(result).to include(pnl: -800.0, ltp_stale: true)
  end

  it 'serializes a closed position with its exit reason and time' do
    result = described_class.closed_hash(row, details)

    expect(result).to include(pnl: -4000.0, exit_price: 450.0, exit_reason: 'TIME_STOP', direction: 'BEARISH')
  end

  describe '.merge_stats' do
    let(:rails_stats) do
      { total_trades: 1, winners: 1, losers: 0, active_positions: 0, realized_pnl_rupees: 100.0,
        unrealized_pnl_rupees: 0.0, total_pnl_rupees: 100.0, win_rate: 100.0 }
    end

    before do
      allow(described_class).to receive_messages(enabled?: true, closed_positions: [{ pnl: -4000.0 }],
                                                 open_positions: [{ pnl: -800.0 }])
      allow(AgentPosition).to receive(:wallet_initial_inr).and_return(1_000_000.0)
    end

    it 'adds agent trades and open pnl to the tracker stats' do
      result = described_class.merge_stats(rails_stats, Time.zone.today, {})

      expect(result).to include(total_trades: 2, winners: 1, losers: 1, active_positions: 1, win_rate: 50.0,
                                realized_pnl_rupees: -3900.0, unrealized_pnl_rupees: -800.0, total_pnl_rupees: -4700.0,
                                total_pnl_pct: -0.47)
    end

    it 'leaves stats untouched when the rails engine is selected' do
      allow(described_class).to receive(:enabled?).and_return(false)

      expect(described_class.merge_stats(rails_stats, Time.zone.today, {})).to eq(rails_stats)
    end
  end

  it 'falls back to an empty list when the agent database is unreachable' do
    allow(AgentPosition).to receive(:open_now).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect(described_class.open_positions({})).to eq([])
  end
end
