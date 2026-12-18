class Compliment < ApplicationRecord
  belongs_to :giver, class_name: "User"
  belongs_to :receiver, class_name: "User"
  belongs_to :classroom
  belongs_to :compliment_preset, optional: true
  has_many :student_activity_notes, as: :source, dependent: :destroy

  validates :classroom, presence: true
  validates :given_at, presence: true

  scope :given_on, ->(date) { where(given_at: date.all_day) }
  scope :latest_first, -> { order(given_at: :desc, id: :desc) }

  def self.average_count(total_count:, student_count:)
    student_count.zero? ? Rational(0) : Rational(total_count, student_count)
  end

  def self.cancel_latest_today!(classroom:, receiver_id:, compliment_id:)
    # Serialize grants and cancellations while allowing foreign-key checks from coupon events.
    classroom.with_lock("FOR NO KEY UPDATE", requires_new: true) do
      membership = classroom.classroom_memberships.student.active.lock.find_by!(user_id: receiver_id)
      receiver = membership.user

      receiver.with_lock do
        raise ActiveRecord::RecordNotFound unless receiver.student?

        latest = where(classroom: classroom, receiver: receiver)
          .given_on(Time.zone.today).latest_first.lock.first
        next :not_available unless latest && latest.id.to_s == compliment_id.to_s
        next :invalid_points unless receiver.points&.positive?

        latest.destroy!
        receiver.decrement!(:points)
        :cancelled
      end
    end
  end
end
