module SchoolWorkspacePrepareable
  extend ActiveSupport::Concern

  private

  def prepare_school_workspace
    prepare_school_overview
    @can_manage_operations = policy(@school).manage_operations?
    prepare_closure_calendar
    @school_closures = @school.school_closures.order(starts_on: :asc, ends_on: :asc, id: :asc)
  end

  def prepare_school_overview
    @classroom_count = @school.classrooms.count
    @teacher_count = @school.school_memberships.joins(:user).where(users: { active: true }).count
    @managers = @school.school_memberships.manager.joins(:user).includes(:user).where(users: { active: true }).map(&:user)
  end

  def prepare_school_settings
    @managers = @school.school_memberships.manager.includes(:user).order(:id)
    @manager_candidates = @school.school_memberships
      .joins(:user).includes(:user).where(users: { active: true })
      .order(:role, :id)
      .map(&:user)
  end

  def prepare_closure_calendar
    @calendar_month = calendar_month_from_param
    @calendar_month_param = @calendar_month.strftime("%Y-%m")
    @previous_calendar_month_param = @calendar_month.prev_month.strftime("%Y-%m")
    @next_calendar_month_param = @calendar_month.next_month.strftime("%Y-%m")
    @calendar_weeks = SchoolCalendar.month_weeks(@calendar_month)
    @today = Time.zone.today

    calendar_range = @calendar_weeks.first.first..@calendar_weeks.last.last
    school_calendar = SchoolCalendar.new(@school)
    @school_closures_by_date = school_calendar.closures_by_date(calendar_range)
    @public_holidays_by_date = school_calendar.public_holidays_by_date(calendar_range)
  end

  def calendar_month_param
    calendar_month_from_param.strftime("%Y-%m")
  end

  def calendar_month_from_param
    value = params[:month].to_s
    return Time.zone.today.beginning_of_month unless value.match?(/\A\d{4}-\d{2}\z/)

    Date.strptime("#{value}-01", "%Y-%m-%d")
  rescue ArgumentError
    Time.zone.today.beginning_of_month
  end
end
