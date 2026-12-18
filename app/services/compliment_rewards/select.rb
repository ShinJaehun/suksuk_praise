module ComplimentRewards
  class Select
    class Unavailable < StandardError; end

    def self.call(classroom:, period:, now: Time.zone.now, requested_period_start_on: nil, selection_id: nil)
      classroom.with_lock do
        raise Unavailable unless classroom.compliment_reward_selection_available_for?(period, date: now.to_date)

        period_start_on = UserCoupon.period_start_for(period, now: now)
        if requested_period_start_on.present? && requested_period_start_on.to_s != period_start_on.to_s
          raise Unavailable
        end
        selection = classroom.compliment_reward_selections.find_by(period: period, period_start_on: period_start_on)
        raise Unavailable if selection_id.present? && selection&.id.to_s != selection_id.to_s
        next selection if selection

        student_ids = classroom.students.pluck(:id)
        next if student_ids.empty?

        counts = classroom.compliments
          .where(receiver_id: student_ids, given_at: ComplimentKings::Pick.range_for(period, now: now))
          .group(:receiver_id).count
        total = counts.values.sum
        next if total.zero?

        average = Compliment.average_count(total_count: total, student_count: student_ids.size)
        selected_counts = counts.select { |_, count| count >= average }
        next if selected_counts.empty?

        classroom.compliment_reward_selections.create!(
          period: period,
          period_start_on: period_start_on,
          student_count: student_ids.size,
          compliment_count: total,
          selected_counts: selected_counts.transform_keys(&:to_s)
        )
      end
    end
  end
end
