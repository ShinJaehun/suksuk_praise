require "rails_helper"
require "timeout"

RSpec.describe "Compliment reward concurrency", type: :model do
  include ActiveSupport::Testing::TimeHelpers

  self.use_transactional_tests = false

  around do |example|
    travel_to(Time.zone.local(2026, 7, 31, 12)) { example.run }
  end

  before do
    @workers = []
    @school = create(:school)
    @classroom = create(:classroom, school: @school, weekly_compliment_reward_enabled: true)
    @teacher = create(:user, :admin)
    @student = create(:user, :student)
    create(:classroom_membership, classroom: @classroom, user: @student, role: "student")
    create(:compliment, classroom: @classroom, giver: @teacher, receiver: @student, given_at: Time.current)
    @template = create(:coupon_template, created_by: @teacher, active: true, weight: 100)
  end

  after do
    @workers.each { |worker| worker.join if worker.alive? }
  ensure
    if @classroom
      CouponEvent.where(classroom: @classroom).destroy_all
      UserCoupon.where(classroom: @classroom).destroy_all
      @classroom.compliment_reward_selections.destroy_all
      @classroom.compliments.destroy_all
      @classroom.classroom_memberships.destroy_all
      @classroom.destroy!
    end
    @template&.destroy!
    @student&.destroy!
    @teacher&.destroy!
    @school&.destroy!
  end

  it "finalizes only one selection when two workers select the same period" do
    ready = Queue.new
    @classroom.with_lock do
      2.times do
        @workers << Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            classroom = Classroom.find(@classroom.id)
            ready << true
            ComplimentRewards::Select.call(classroom: classroom, period: "weekly").id
          end
        end
      end
      Timeout.timeout(10) { 2.times { ready.pop } }
    end

    selection_ids = @workers.map(&:value)
    expect(selection_ids.uniq.size).to eq(1)
    expect(@classroom.compliment_reward_selections.pluck(:id)).to eq(selection_ids.uniq)
  end

  it "allows only one issuance when two draws pass the duplicate check concurrently" do
    selection = ComplimentRewards::Select.call(classroom: @classroom, period: "weekly")
    ready = Queue.new
    release = Queue.new

    allow(CouponDraw::Issue).to receive(:weighted_pick_from_scope).and_wrap_original do |method, scope|
      ready << true
      release.pop
      method.call(scope)
    end

    2.times do
      @workers << Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          CouponDraw::Issue.call(
            classroom: Classroom.find(@classroom.id),
            basis: "weekly", mode: "weekly_reward", selection_id: selection.id,
            issued_by: User.find(@teacher.id), target_user_id: @student.id
          )
          :issued
        rescue CouponDraw::Issue::DuplicatePeriodError, ActiveRecord::RecordNotUnique
          :duplicate
        end
      end
    end

    begin
      Timeout.timeout(10) { 2.times { ready.pop } }
    ensure
      2.times { release << true }
    end

    expect(@workers.map(&:value)).to contain_exactly(:issued, :duplicate)
    expect(UserCoupon.where(classroom: @classroom, basis_tag: "weekly_reward").count).to eq(1)
    expect(CouponEvent.where(classroom: @classroom, action: "issued").count).to eq(1)
  end
end
