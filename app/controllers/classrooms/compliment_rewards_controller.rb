class Classrooms::ComplimentRewardsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_classroom

  def select
    authorize @classroom, :draw_coupon?

    period = params[:period].to_s
    raise ActiveRecord::RecordNotFound unless @classroom.compliment_reward_enabled_for?(period)

    now = Time.zone.now
    selection = ComplimentRewards::Select.call(
      classroom: @classroom,
      period: period,
      now: now,
      requested_period_start_on: params[:period_start_on],
      selection_id: params[:selection_id]
    )

    @reward_card = ComplimentRewards::Card.new(
      classroom: @classroom,
      period: period,
      period_start_on: selection&.period_start_on || UserCoupon.period_start_for(period, now: now),
      selection: selection
    )

    respond_to do |format|
      format.html do
        flash[:alert] = t("classrooms.compliment_rewards.empty") unless selection
        redirect_to classroom_path(@classroom), status: :see_other
      end
      format.turbo_stream { render "classrooms/select_compliment_reward", layout: false }
    end
  rescue ComplimentRewards::Select::Unavailable
    respond_to do |format|
      format.any(:html, :turbo_stream) { redirect_to classroom_path(@classroom), status: :see_other }
      format.json { head :forbidden }
    end
  end

  private

  def set_classroom
    @classroom = Classroom.find(params[:id])
  end
end
