module StudentDashboardLoader
  extend ActiveSupport::Concern

  MIN_STUDENT_MONTH_OFFSET = -120

  private

  def load_student_activity_dashboard!(student:, classroom:, &activity_path)
    @student_dashboard_period = params[:period] == "month" ? "month" : "week"
    @today = Time.zone.today
    @student_period_paths = { "week" => activity_path.call, "month" => activity_path.call(period: "month") }

    if @student_dashboard_period == "month"
      month_offset = student_month_offset
      @period_start = @today.beginning_of_month.advance(months: month_offset)
      @period_end = [ @period_start.end_of_month, @today ].min
    else
      week_offset = params[:week_offset].to_i
      @period_start = @today.beginning_of_week(:monday).advance(weeks: week_offset)
      @period_end = @period_start + 4.days
    end

    compliments = Compliment.where(classroom: classroom, receiver: student)
    coupons = UserCoupon.where(classroom: classroom, user: student)
    range = @period_start.beginning_of_day..@period_end.end_of_day
    counts_by_date = student_activity_by_date(compliments, coupons, range)

    @student_dashboard_summary = {
      total_praise_count: compliments.count,
      held_coupon_count: coupons.issued.count,
      praise_count: counts_by_date.fetch("compliments").values.sum,
      issued_coupon_count: counts_by_date.fetch("issued").values.sum,
      used_coupon_count: counts_by_date.fetch("used").values.sum
    }

    if @student_dashboard_period == "month"
      prepare_student_monthly_activity(classroom, counts_by_date, month_offset, activity_path)
    else
      @previous_week_path = activity_path.call(week_offset: week_offset - 1)
      @next_week_path = activity_path.call(week_offset: week_offset + 1)
      prepare_student_weekly_activity(counts_by_date)
    end
  end

  def student_activity_by_date(compliments, coupons, range)
    received = Hash.new(0)
    issued = Hash.new(0)
    used = Hash.new(0)

    compliments.where(given_at: range).pluck(:given_at).each do |given_at|
      received[given_at.in_time_zone.to_date] += 1
    end
    coupons.where(issued_at: range).or(coupons.where(used_at: range)).pluck(:issued_at, :used_at).each do |issued_at, used_at|
      issued[issued_at.in_time_zone.to_date] += 1 if range.cover?(issued_at)
      used[used_at.in_time_zone.to_date] += 1 if used_at && range.cover?(used_at)
    end

    { "compliments" => received, "issued" => issued, "used" => used }
  end

  def student_month_offset
    value = params[:month_offset]
    return 0 unless value.is_a?(String) && value.match?(/\A-?\d{1,3}\z/)

    offset = value.to_i
    offset.between?(MIN_STUDENT_MONTH_OFFSET, 0) ? offset : 0
  end

  def prepare_student_monthly_activity(classroom, counts_by_date, month_offset, activity_path)
    @metric = params[:metric].presence_in(counts_by_date.keys) || "compliments"
    @daily_counts = counts_by_date.fetch(@metric)
    @daily_maximum = @daily_counts.values.max.to_i
    @selected_metric_count_key = "dashboard.counts.#{@metric}"

    @calendar_weeks = SchoolCalendar.month_weeks(@period_start)
    range = @calendar_weeks.first.first..@calendar_weeks.last.last
    school_calendar = SchoolCalendar.new(classroom.school)
    @calendar_public_holidays = school_calendar.public_holidays_by_date(range)
    @calendar_closures = school_calendar.closures_by_date(range)

    @period_links = [
      [ "previous", month_offset - 1, month_offset > MIN_STUDENT_MONTH_OFFSET ],
      [ "current", 0, month_offset.negative? ],
      [ "next", month_offset + 1, month_offset.negative? ]
    ].map do |kind, offset, available|
      {
        label: t("dashboard.period_navigation.month.#{kind}"),
        path: (activity_path.call(period: "month", month_offset: offset, metric: @metric) if available)
      }
    end
    @metric_links = counts_by_date.keys.map do |metric|
      {
        key: metric,
        label: t("dashboard.comparison.#{metric}"),
        path: activity_path.call(period: "month", month_offset: month_offset, metric: metric),
        active: metric == @metric
      }
    end
  end

  def prepare_student_weekly_activity(counts_by_date)
    compliments = counts_by_date.fetch("compliments")
    issued = counts_by_date.fetch("issued")
    used = counts_by_date.fetch("used")
    @weekly_activity_empty = counts_by_date.values.all?(&:empty?)

    @weekly_activity = (@period_start..@period_end).zip(%w[월 화 수 목 금]).map do |date, label|
      {
        date: date,
        label: label,
        praise_count: compliments[date],
        issued_coupon_count: issued[date],
        used_coupon_count: used[date]
      }
    end

    prepare_student_dashboard_graph!(compliments)
  end

  def prepare_student_dashboard_graph!(compliment_counts_by_date)
    weekly_praise_max = compliment_counts_by_date.values.max.to_i
    raw_tick_step = [ weekly_praise_max.fdiv(4), 1 ].max
    magnitude = 10**Math.log10(raw_tick_step).floor
    normalized_tick_step = raw_tick_step.fdiv(magnitude)
    nice_multiplier =
      if normalized_tick_step <= 1
        1
      elsif normalized_tick_step <= 2
        2
      elsif normalized_tick_step <= 5
        5
      else
        10
      end
    y_axis_tick_step = nice_multiplier * magnitude
    @y_axis_max = y_axis_tick_step * 4
    @y_axis_ticks = (0..4).map do |index|
      value = index * y_axis_tick_step
      { value: value, y: 115 - (index * 20) }
    end
    @weekly_activity.each_with_index do |activity, index|
      activity[:x] = 50 + (index * 100)
      activity[:y] = 115 - (activity[:praise_count].fdiv(@y_axis_max) * 80).round
    end

    first_point = @weekly_activity.first
    curve_segments = @weekly_activity.each_cons(2).map do |start_point, end_point|
      midpoint_x = (start_point[:x] + end_point[:x]) / 2
      "C #{midpoint_x} #{start_point[:y]}, #{midpoint_x} #{end_point[:y]}, #{end_point[:x]} #{end_point[:y]}"
    end
    @weekly_praise_path = [ "M #{first_point[:x]} #{first_point[:y]}", *curve_segments ].join(" ")
  end
end
