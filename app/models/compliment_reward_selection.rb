class ComplimentRewardSelection < ApplicationRecord
  belongs_to :classroom

  validates :period, inclusion: { in: Classroom::COMPLIMENT_REWARD_PERIODS }
  validates :period_start_on, :selected_counts, presence: true
  validates :student_count, :compliment_count, numericality: { only_integer: true, greater_than: 0 }

  def average
    Compliment.average_count(total_count: compliment_count, student_count: student_count)
  end

  def basis_tag
    "#{period}_reward"
  end

  def selected_student_ids
    selected_counts.keys.map(&:to_i)
  end

  def includes_student?(student_id)
    selected_counts.key?(student_id.to_s)
  end

  def issued_student_ids
    classroom.user_coupons.where(
      issuance_basis: period,
      basis_tag: basis_tag,
      period_start_on: period_start_on,
      user_id: selected_student_ids
    ).pluck(:user_id)
  end
end
