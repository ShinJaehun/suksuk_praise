class ComplimentsController < ApplicationController
  include UserShowDataLoader

  before_action :authenticate_user!
  before_action :set_classroom, only: %i[new create destroy]

  DUP_WINDOW = 1.second

  def new
    authorize @classroom, :show?
    authorize @classroom, :create_compliment?

    @receiver = @classroom.classroom_memberships.find_by!(
      user_id: compliment_params[:receiver_id],
      role: "student",
      status: "active"
    ).user
    @compliment_presets = active_compliment_presets

    render layout: false if turbo_frame_request?
  end

  def create
    authorize @classroom, :show?
    authorize @classroom, :create_compliment?

    @receiver = @classroom.classroom_memberships.find_by!(
      user_id: compliment_params[:receiver_id],
      role: "student",
      status: "active"
    ).user

    now = Time.current
    @compliment_preset = find_compliment_preset
    reason = @compliment_preset&.title

    created_compliment = @classroom.with_lock do
      if Compliment.where(
           classroom_id: @classroom.id,
           giver_id:     current_user.id,
           receiver_id:  @receiver.id
         ).where("given_at >= ?", now - DUP_WINDOW).exists?

        load_user_show_data!(
          user: @receiver,
          classroom: @classroom,
          include_recent_issued: false,
          recent_in_classroom: true
        )
        load_active_compliment_presets
        message = t("compliments.create.duplicate")
        return respond_to do |f|
          f.html { redirect_back fallback_location: classroom_student_path(@classroom, @receiver),
            alert: message, status: :see_other }
          f.turbo_stream do
            flash.now[:alert] = message
            render :create, layout: "application", status: :conflict
          end
          f.json { render json: { ok: false, error: "duplicate_request" }, status: :conflict }
        end
      end

      ApplicationRecord.transaction(requires_new: true) do
        compliment = Compliment.create!(
          classroom_id: @classroom.id,
          giver_id:     current_user.id,
          receiver_id:  @receiver.id,
          given_at:     now,
          compliment_preset: @compliment_preset,
          reason: reason
        )
        @receiver.increment!(:points)
        compliment
      end
    end

    load_user_show_data!(
      user: @receiver,
      classroom: @classroom,
      include_recent_issued: false,
      recent_in_classroom: true
    )
    load_active_compliment_presets

    respond_to do |f|
      f.html { redirect_to classroom_student_path(@classroom, @receiver), status: :see_other }
      f.turbo_stream { render :create, layout: "application", locals: { created_compliment: created_compliment } }
      f.json { render json: { ok: true, receiver_id: @receiver.id }, status: :created }
    end

  rescue ActiveRecord::RecordInvalid => e
    if @receiver.present?
      load_user_show_data!(
        user: @receiver,
        classroom: @classroom,
        include_recent_issued: false,
        recent_in_classroom: true
      )
      load_active_compliment_presets
    end
    message = t("compliments.create.failure", detail: e.message)
    respond_to do |f|
      f.html { redirect_back fallback_location: classroom_student_path(@classroom, @receiver),
        alert: message, status: :see_other }
      f.turbo_stream do
        flash.now[:alert] = message
        render layout: "application", status: :unprocessable_content
      end
      f.json { render json: { ok: false, error: e.message }, status: :unprocessable_content }
    end
  end

  def destroy
    authorize @classroom, :cancel_compliment?

    result = Compliment.cancel_latest_today!(
      classroom: @classroom,
      receiver_id: params[:student_id],
      compliment_id: params[:id]
    )

    if result == :cancelled
      respond_to do |format|
        format.any(:html, :turbo_stream) do
          redirect_to cancellation_return_path, notice: t("compliments.destroy.success"), status: :see_other, allow_other_host: false
        end
        format.json { render json: { ok: true } }
      end
    else
      respond_with_cancellation_failure(result, status: result == :not_available ? :conflict : :unprocessable_content)
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed
    respond_with_cancellation_failure(:failure, status: :unprocessable_content)
  end

  private

  def respond_with_cancellation_failure(error, status:)
    respond_to do |format|
      format.any(:html, :turbo_stream) do
        redirect_to cancellation_return_path, alert: t("compliments.destroy.#{error}"), status: :see_other, allow_other_host: false
      end
      format.json { render json: { ok: false, error: error.to_s }, status: status }
    end
  end

  def cancellation_return_path
    student_id = params[:student_id]
    fallback = classroom_student_path(@classroom, student_id)
    allowed_paths = [
      fallback,
      dashboard_classroom_student_path(@classroom, student_id),
      activity_classroom_student_path(@classroom, student_id),
      classroom_student_messages_path(@classroom, student_id)
    ]
    referer = URI.parse(url_from(request.referer).to_s)
    return fallback if referer.host && referer.host != request.host
    return fallback unless allowed_paths.include?(referer.path)

    [ referer.path, referer.query ].compact.join("?")
  rescue URI::InvalidURIError
    fallback
  end

  def set_classroom
    @classroom = Classroom.find(params[:classroom_id])
  end

  def compliment_params
    params.require(:compliment).permit(:receiver_id, :compliment_preset_id)
  end

  def active_compliment_presets
    current_user.compliment_presets.active.ordered
  end

  def load_active_compliment_presets
    @active_compliment_presets = active_compliment_presets
  end

  def find_compliment_preset
    return nil if compliment_params[:compliment_preset_id].blank?

    active_compliment_presets.find(compliment_params[:compliment_preset_id])
  end
end
