# frozen_string_literal: true

# Read-only view of options-trading-agent's paper positions. The agent owns its own `trading` database, so
# this model connects there directly instead of through the Rails primary.
class AgentPosition < ApplicationRecord
  self.table_name = 'paper_positions'
  self.primary_key = 'position_id'
  # Lazy: no socket is opened until the first query, so apps without the agent database boot normally.
  establish_connection(ENV.fetch('AGENT_DATABASE_URL', 'postgres://127.0.0.1:5432/trading'))

  scope :open_now, -> { where(status: 'OPEN') }
  scope :closed_on, ->(date) { where(status: 'CLOSED', closed_at: date.all_day) }

  def readonly?
    true
  end

  # Entry-time facts the position row lacks (contract name, strategy, direction), keyed by position_id.
  def self.entry_details(position_ids)
    return {} if position_ids.empty?

    sql = sanitize_sql_array(["SELECT correlation_id, record FROM trade_events WHERE event_type = 'entry_submitted' AND correlation_id IN (?)", position_ids])
    connection.select_rows(sql).to_h { |id, record| [id, JSON.parse(record)] }
  end

  def self.wallet_initial_inr
    connection.select_value('SELECT COALESCE(SUM(initial_inr), 0) FROM paper_wallets').to_f
  end

  def self.wallet_balance_inr
    connection.select_value('SELECT COALESCE(SUM(balance_inr), 0) FROM paper_wallets').to_f
  end
end
