class SchoolCalendar
  def self.month_weeks(month)
    starts_on = month.beginning_of_month.beginning_of_week(:sunday)
    ends_on = month.end_of_month.end_of_week(:sunday)
    (starts_on..ends_on).each_slice(7).to_a
  end

  def initialize(school)
    @school = school
  end

  def school_day?(value)
    date = normalize_date(value)

    weekday?(date) && !PublicHoliday.exists?(date: date) && !closed_on?(date)
  end

  def last_school_day_of_week(value)
    date = normalize_date(value)
    last_school_day_in(date.beginning_of_week(:monday)..date.end_of_week(:monday))
  end

  def last_school_day_of_month(value)
    date = normalize_date(value)
    last_school_day_in(date.beginning_of_month..date.end_of_month)
  end

  def public_holidays_by_date(range)
    PublicHoliday.where(date: range).order(:date, :id).group_by(&:date)
  end

  def closures_by_date(range)
    closures = school.school_closures
      .where("starts_on <= ? AND ends_on >= ?", range.end, range.begin)
      .order(:starts_on, :ends_on, :id)

    closures.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |closure, grouped|
      ([ closure.starts_on, range.begin ].max..[ closure.ends_on, range.end ].min).each do |date|
        grouped[date] << closure
      end
    end
  end

  private

  attr_reader :school

  def normalize_date(value)
    return value.to_date if value.is_a?(Date) || value.is_a?(Time) || value.is_a?(ActiveSupport::TimeWithZone)

    raise ArgumentError, "date must be a Date or Time"
  end

  def closed_on?(date)
    school.school_closures
      .where("starts_on <= ? AND ends_on >= ?", date, date)
      .exists?
  end

  def last_school_day_in(range)
    closures = school.school_closures
      .where("starts_on <= ? AND ends_on >= ?", range.end, range.begin)
      .pluck(:starts_on, :ends_on)
    holiday_dates = PublicHoliday.where(date: range).pluck(:date)

    range.to_a.reverse.find do |date|
      weekday?(date) &&
        !holiday_dates.include?(date) &&
        closures.none? { |starts_on, ends_on| starts_on <= date && ends_on >= date }
    end
  end

  def weekday?(date)
    !date.saturday? && !date.sunday?
  end
end
