require "rails_helper"

RSpec.describe ComplimentRewards::Select, type: :service do
  include ActiveSupport::Testing::TimeHelpers

  let(:classroom) { create(:classroom, weekly_compliment_reward_enabled: true, monthly_compliment_reward_enabled: true) }
  let(:teacher) { create(:user, :teacher) }
  let(:friday) { Time.zone.local(2026, 4, 10, 12) }

  def student_with_compliments(count, given_at: friday, status: "active")
    student = create(:user, :student, points: count)
    create(:classroom_membership, classroom: classroom, user: student, role: "student", status: status)
    count.times do
      create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: given_at)
    end
    student
  end

  it "includes enrolled students with no compliments in the average and selects everyone at the average or above" do
    first = student_with_compliments(2)
    second = student_with_compliments(1)
    third = student_with_compliments(1)
    student_with_compliments(0)
    student_with_compliments(20, status: "inactive")

    selection = described_class.call(classroom: classroom, period: "weekly", now: friday)

    expect(selection).to have_attributes(student_count: 4, compliment_count: 4, average: Rational(1))
    expect(selection.selected_counts).to eq(first.id.to_s => 2, second.id.to_s => 1, third.id.to_s => 1)
    expect(selection.period_start_on).to eq(Date.new(2026, 4, 6))
  end

  it "compares against a fractional average without rounding down" do
    winner = student_with_compliments(3)
    student_with_compliments(1)
    student_with_compliments(0)

    selection = described_class.call(classroom: classroom, period: "weekly", now: friday)

    expect(selection.average).to eq(Rational(4, 3))
    expect(selection.selected_counts).to eq(winner.id.to_s => 3)
  end

  it "counts the whole month even if the reward was enabled later" do
    classroom.update!(monthly_compliment_reward_enabled: false)
    student = student_with_compliments(2, given_at: Time.zone.local(2026, 4, 2, 10))
    student_with_compliments(5, given_at: Time.zone.local(2026, 3, 31, 10))
    classroom.update!(monthly_compliment_reward_enabled: true)

    selection = described_class.call(classroom: classroom, period: "monthly", now: Time.zone.local(2026, 4, 30, 12))

    expect(selection).to have_attributes(student_count: 2, compliment_count: 2, period_start_on: Date.new(2026, 4, 1))
    expect(selection.selected_counts).to eq(student.id.to_s => 2)
  end

  it "excludes compliments outside the current week" do
    student = student_with_compliments(1, given_at: Time.zone.local(2026, 4, 6, 9))
    student_with_compliments(5, given_at: Time.zone.local(2026, 4, 5, 12))

    selection = described_class.call(classroom: classroom, period: "weekly", now: friday)

    expect(selection.selected_counts).to eq(student.id.to_s => 1)
  end

  it "does not finalize a reward when the classroom is empty or nobody has compliments" do
    expect(described_class.call(classroom: classroom, period: "weekly", now: friday)).to be_nil
    student_with_compliments(0)
    expect(described_class.call(classroom: classroom, period: "weekly", now: friday)).to be_nil
    expect(classroom.compliment_reward_selections).to be_empty
  end

  it "rejects disabled periods, non-selection days and requests for an earlier period" do
    classroom.update!(weekly_compliment_reward_enabled: false)
    student_with_compliments(1)
    expect {
      described_class.call(classroom: classroom, period: "weekly", now: friday)
    }.to raise_error(described_class::Unavailable)

    expect {
      described_class.call(classroom: classroom, period: "monthly", now: friday)
    }.to raise_error(described_class::Unavailable)

    classroom.update!(weekly_compliment_reward_enabled: true)
    expect {
      described_class.call(classroom: classroom, period: "weekly", now: friday, requested_period_start_on: "2026-03-30")
    }.to raise_error(described_class::Unavailable)
  end

  it "uses the same last school day as the weekly king when Friday is closed" do
    create(:school_closure, school: classroom.school, starts_on: friday.to_date, ends_on: friday.to_date)
    student = student_with_compliments(1, given_at: friday - 1.day)

    expect {
      described_class.call(classroom: classroom, period: "weekly", now: friday)
    }.to raise_error(described_class::Unavailable)

    selection = described_class.call(classroom: classroom, period: "weekly", now: friday - 1.day)
    expect(selection.selected_counts).to eq(student.id.to_s => 1)

    expect {
      described_class.call(classroom: classroom, period: "weekly", now: friday, selection_id: selection.id)
    }.to raise_error(described_class::Unavailable)
    expect(selection.reload.selected_counts).to eq(student.id.to_s => 1)
  end

  it "reflects cancellation before selection and preserves the finalized selection after cancellation" do
    travel_to friday do
      first = student_with_compliments(1)
      second = student_with_compliments(1)
      student_with_compliments(0)
      cancelled = classroom.compliments.find_by!(receiver: first)
      expect(Compliment.cancel_latest_today!(classroom: classroom, receiver_id: first.id, compliment_id: cancelled.id)).to eq(:cancelled)

      selection = described_class.call(classroom: classroom, period: "weekly")
      expect(selection.selected_counts).to eq(second.id.to_s => 1)

      latest = classroom.compliments.find_by!(receiver: second)
      expect(Compliment.cancel_latest_today!(classroom: classroom, receiver_id: second.id, compliment_id: latest.id)).to eq(:cancelled)

      expect(described_class.call(classroom: classroom, period: "weekly")).to eq(selection)
      expect(selection.reload).to have_attributes(compliment_count: 1, selected_counts: { second.id.to_s => 1 })
      expect(classroom.compliment_reward_selections.count).to eq(1)
    end
  end
end
