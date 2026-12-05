# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Agent visibility on the dashboard API' do
  let(:opened_at) { Time.zone.parse('2026-12-01 10:55:22') }
  let(:row_struct) do
    Struct.new(:position_id, :underlying, :quantity, :average_price, :stop_loss_price, :target_price, :exchange_segment,
               :opened_at, :closed_at, :exit_price, :exit_reason, :realized_pnl_inr, :expiry, :status, keyword_init: true)
  end
  let(:closed_row) do
    row_struct.new(position_id: 'P1', underlying: 'SENSEX', quantity: 80, average_price: 500, stop_loss_price: 250,
                   target_price: 750, exchange_segment: 'BSE_FNO', opened_at: opened_at, closed_at: opened_at + 30.minutes,
                   exit_price: 450, exit_reason: 'TIME_STOP', realized_pnl_inr: -4000, expiry: Date.new(2026, 12, 3),
                   status: 'CLOSED')
  end
  let(:details) do
    { 'P1' => { 'contract' => 'SENSEX 03 DEC 84400 PUT', 'direction' => 'BEARISH', 'optionType' => 'PE', 'strategy' => 'rails:supertrend_v1',
                'expiry' => '2026-12-03' } }
  end

  before do
    allow(Positions::AgentSource).to receive(:enabled?).and_return(true)
    allow(TradeIntents::AgentSnapshot).to receive(:read).and_return(nil)
    allow(AgentPosition).to receive(:entry_details).and_return(details)
  end

  describe 'GET /api/positions/:id for an agent position' do
    it 'returns entry, exit, protection and entry context' do
      allow(AgentPosition).to receive(:find_by).with(position_id: 'P1').and_return(closed_row)

      get '/api/positions/agent:P1'

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('symbol' => 'SENSEX 03 DEC 84400 PUT', 'entry_price' => 500.0,
                                              'sl_price' => 250.0, 'tp_price' => 750.0, 'exit_reason' => 'TIME_STOP')
      expect(response.parsed_body['entry_context']).to include('alpha_source' => 'rails:supertrend_v1', 'expiry_date' => '2026-12-03')
    end

    it 'returns 404 for an unknown agent id' do
      allow(AgentPosition).to receive(:find_by).with(position_id: 'NOPE').and_return(nil)

      get '/api/positions/agent:NOPE'

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /api/positions closed-trade filters' do
    let(:bullish_row) { closed_row.dup.tap { |r| r.position_id = 'P2' } }
    let(:closed_scope) { instance_double(ActiveRecord::Relation, order: [closed_row, bullish_row]) }

    before do
      allow(AgentPosition).to receive_messages(closed_on: closed_scope, open_now: instance_double(ActiveRecord::Relation, order: []))
      allow(AgentPosition).to receive(:entry_details).and_return(
        details.merge('P2' => details['P1'].merge('contract' => 'SENSEX 03 DEC 84500 CALL', 'direction' => 'BULLISH', 'optionType' => 'CE'))
      )
    end

    def closed_symbols
      response.parsed_body['closed'].pluck('symbol')
    end

    it 'keeps only PE agent rows for option_type=PE' do
      get '/api/positions', params: { option_type: 'PE' }

      expect(closed_symbols).to eq(['SENSEX 03 DEC 84400 PUT'])
    end

    it 'keeps only CE agent rows for option_type=CE' do
      get '/api/positions', params: { option_type: 'CE' }

      expect(closed_symbols).to eq(['SENSEX 03 DEC 84500 CALL'])
    end

    it 'drops agent rows for side=SELL because the agent only buys to open' do
      get '/api/positions', params: { side: 'SELL' }

      expect(closed_symbols).to be_empty
    end
  end

  describe 'GET /api/orders with agent positions' do
    let(:open_row) { closed_row.dup.tap { |r| r.position_id = 'P9'; r.status = 'OPEN'; r.closed_at = nil; r.opened_at = Time.zone.parse('2026-12-01 11:40') } }

    before do
      allow(AgentPosition).to receive(:entry_details).and_return(details)
      allow(AgentPosition).to receive(:open_now).and_return(instance_double(ActiveRecord::Relation, order: [open_row]))
      allow(AgentPosition).to receive(:closed_on).and_return(instance_double(ActiveRecord::Relation, order: [closed_row]))
    end

    it 'includes agent orders, newest first' do
      get '/api/orders'

      ids = response.parsed_body['orders'].pluck('id')
      expect(ids).to eq(['agent:P9', 'agent:P1'])
    end
  end
end
