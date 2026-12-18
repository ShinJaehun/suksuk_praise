require "rails_helper"
require "timeout"

RSpec.describe "Compliment cancellation concurrency", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  # The competing operations must see committed records on separate connections.
  self.use_transactional_tests = false

  around do |example|
    travel_to(Time.zone.local(2026, 4, 7, 10)) do
      example.run
    end
  end

  before do
    @workers = []
    @school = create(:school)
    @classroom = create(:classroom, school: @school)
    @student = create(:user, :student, points: 2)
    @giver = create(:user, :admin)
    create(:classroom_membership, classroom: @classroom, user: @student, role: "student")
    @previous = create(:compliment, classroom: @classroom, receiver: @student, giver: @giver, given_at: 2.minutes.ago)
    @latest = create(:compliment, classroom: @classroom, receiver: @student, giver: @giver, given_at: 1.minute.ago)
  end

  after do
    @workers.each { |worker| worker.join if worker.alive? }
  ensure
    if @classroom
      Compliment.where(classroom: @classroom).destroy_all
      @classroom.classroom_memberships.destroy_all
      @classroom.destroy!
    end
    @student&.destroy!
    @giver&.destroy!
    @school&.destroy!
  end

  it "allows only one of two overlapping cancellations of the same compliment" do
    ready = Queue.new
    @classroom.with_lock do
      2.times { start_cancellation(ready) }
      Timeout.timeout(10) { 2.times { ready.pop } }
    end

    expect(@workers.map(&:value)).to contain_exactly(:cancelled, :not_available)
    expect(Compliment.where(classroom: @classroom, receiver: @student)).to contain_exactly(@previous)
    expect(@student.reload.points).to eq(1)
  end

  it "rejects a waiting cancellation when a new grant commits under the classroom lock first" do
    ready = Queue.new
    granted = @classroom.with_lock do
      start_cancellation(ready)
      Timeout.timeout(10) { ready.pop }

      compliment = Compliment.create!(
        classroom: @classroom, receiver: @student, giver: @giver, given_at: Time.current
      )
      @student.increment!(:points)
      compliment
    end

    expect(@workers.first.value).to eq(:not_available)
    expect(Compliment.where(classroom: @classroom, receiver: @student)).to contain_exactly(@previous, @latest, granted)
    expect(@student.reload.points).to eq(3)
  end

  def start_cancellation(ready)
    classroom_id = @classroom.id
    receiver_id = @student.id
    compliment_id = @latest.id

    @workers << Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        classroom = Classroom.find(classroom_id)
        ready << true
        Compliment.cancel_latest_today!(classroom: classroom, receiver_id: receiver_id, compliment_id: compliment_id)
      end
    end
  end
end
