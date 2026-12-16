module DashboardsHelper
  MIN_ACTIVITY_BUBBLE_RADIUS = 29
  MAX_ACTIVITY_BUBBLE_RADIUS = 48

  def activity_calendar_day(date)
    public_holidays = @calendar_public_holidays.fetch(date, [])
    closures = @calendar_closures.fetch(date, [])
    in_period = date.between?(@period_start, @period_end)
    count = @daily_counts.fetch(date, 0) if in_period
    count_text = t(@selected_metric_count_key, count: count) if in_period
    activity = t("dashboard.calendar.activity", metric: t("dashboard.comparison.#{@metric}"), count_text: count_text) if in_period
    date_label = school_calendar_aria_label(date: date, closures: closures, public_holidays: public_holidays, today: @today)

    {
      classes: class_names(
        "activity-calendar__day",
        "activity-calendar__day--saturday" => date.saturday?,
        "activity-calendar__day--holiday" => date.sunday? || public_holidays.any?,
        "activity-calendar__day--today" => date == @today,
        "activity-calendar__day--muted" => !in_period
      ),
      label: [ date_label, activity ].compact.join(", "),
      count: count,
      count_text: count_text,
      radius: activity_bubble_radius(count.to_i, @daily_maximum),
      public_holidays: public_holidays,
      closures: closures
    }
  end

  def activity_bubble_radius(count, maximum)
    return unless count.positive? && maximum.positive?

    relative_size = Math.sqrt(count.fdiv(maximum).clamp(0, 1))
    (MIN_ACTIVITY_BUBBLE_RADIUS + relative_size * (MAX_ACTIVITY_BUBBLE_RADIUS - MIN_ACTIVITY_BUBBLE_RADIUS)).round(2)
  end
end
