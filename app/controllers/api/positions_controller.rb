# frozen_string_literal: true

module Api
  class PositionsController < ApplicationController
    include Api::TokenAuthenticatable

    before_action :authenticate_dashboard_token!

    ALLOWED_SORT_COLS = %w[exited_at last_pnl_rupees entry_price symbol side quantity].freeze

    def index
      render json: {
        open: open_positions,
        closed: closed_positions,
        available_dates: available_dates,
        summary: filter_summary
      }
    end

    def show
      return show_agent_position if params[:id].to_s.start_with?('agent:')

      tracker = PositionTracker.includes(:watchable, :instrument, :meta_snapshot).find_by(id: params[:id])
      return render json: { error: "not_found" }, status: :not_found unless tracker

      render json: Positions::Serializer.detail(tracker)
    end

    private

    def show_agent_position
      detail = Positions::AgentSource.detail(params.expect(:id).delete_prefix('agent:'))
      detail ? render(json: detail) : render(json: { error: 'not_found' }, status: :not_found)
    end

    def open_positions
      PositionTracker
        .active
        .includes(:watchable, :instrument)
        .map { |tracker| Positions::Serializer.open(tracker) }
        .concat(agent_open_positions)
    end

    def agent_closed_dates
      Positions::AgentSource.enabled? ? Positions::AgentSource.closed_dates : []
    end

    def agent_open_positions
      Positions::AgentSource.enabled? ? Positions::AgentSource.open_positions : []
    end

    # Agent trades honour the date, index and outcome filters; the remaining filters are tracker-specific.
    def agent_closed_positions
      return [] unless Positions::AgentSource.enabled?

      rows = Positions::AgentSource.closed_positions(filter_date)
      rows = rows.select { |row| row[:index_key] == params.expect(:index_key).upcase } if params[:index_key].present?
      rows = rows.select { |row| row[:option_type] == params.expect(:option_type).upcase } if %w[CE PE].include?(params[:option_type].to_s.upcase)
      rows = rows.select { |row| row[:side] == params.expect(:side).upcase } if params[:side].present?
      rows.select { |row| outcome_matches?(row[:pnl]) }
    end

    def outcome_matches?(pnl)
      case params[:outcome]
      when 'profit' then pnl.positive?
      when 'loss' then pnl.negative?
      when 'breakeven' then pnl.between?(-1, 1)
      else true
      end
    end

    def closed_positions
      scope = PositionTracker.exited.includes(:watchable, :instrument)

      # Date filter (defaults to today)
      scope = scope.where(exited_at: filter_date.all_day)

      # Index key filter (stored in meta JSONB)
      scope = scope.where("meta->>'index_key' = ?", params.expect(:index_key).upcase) if params[:index_key].present?

      # Option type: CE or PE suffix on symbol
      if params[:option_type].present?
        type = params.expect(:option_type).upcase
        scope = scope.where("symbol ILIKE ?", "%#{type}") if %w[CE PE].include?(type)
      end

      # Outcome filter based on last_pnl_rupees
      case params[:outcome]
      when "profit"
        scope = scope.where("last_pnl_rupees > 0")
      when "loss"
        scope = scope.where("last_pnl_rupees < 0")
      when "breakeven"
        scope = scope.where("last_pnl_rupees BETWEEN -1 AND 1")
      end

      # Side filter (BUY/SELL)
      scope = scope.where(side: params.expect(:side).upcase) if params[:side].present?

      # Sorting
      col = ALLOWED_SORT_COLS.include?(params[:sort_by]) ? params[:sort_by] : "exited_at"
      dir = params[:sort_dir] == "asc" ? :asc : :desc
      scope = scope.order(col => dir)

      closed = scope.map { |tracker| Positions::Serializer.closed(tracker) } + agent_closed_positions
      params[:sort_by].present? ? closed : closed.sort_by { |row| row[:exited_at].to_s }.reverse
    end

    # Unique trade dates, newest first. Capped at 90 days for the dropdown.
    def available_dates
      PositionTracker
        .exited
        .where.not(exited_at: nil)
        .group(Arel.sql("DATE(exited_at)"))
        .order(Arel.sql("DATE(exited_at) DESC"))
        .limit(90)
        .pluck(Arel.sql("DATE(exited_at)"))
        .map(&:to_s)
        .union(agent_closed_dates)
        .sort.last(90).reverse
    rescue StandardError
      [Positions::IstScope.today_start.to_date.to_s]
    end

    # Day-level summary (ignores secondary filters — always for the full selected date).
    def filter_summary
      base = PositionTracker.exited.where(exited_at: filter_date.all_day)
      agent = Positions::AgentSource.enabled? ? Positions::AgentSource.closed_positions(filter_date) : []
      {
        date: filter_date.to_s,
        total: base.count + agent.size,
        profit_count: base.where("last_pnl_rupees > 0").count + agent.count { |row| row[:pnl].positive? },
        loss_count: base.where("last_pnl_rupees < 0").count + agent.count { |row| row[:pnl].negative? },
        total_pnl: (base.sum(:last_pnl_rupees).to_f + agent.sum { |row| row[:pnl] }).round(2)
      }
    end

    def filter_date
      @filter_date ||= begin
        Date.parse(params[:date].to_s)
      rescue ArgumentError, TypeError
        Positions::IstScope.today_start.to_date
      end
    end
  end
end
