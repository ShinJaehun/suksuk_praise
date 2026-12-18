require "rails_helper"

RSpec.describe "Classroom compliment rewards", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ActionView::RecordIdentifier

  let(:classroom) { create(:classroom, weekly_compliment_reward_enabled: true, monthly_compliment_reward_enabled: true) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student) }
  let(:other_student) { create(:user, :student) }
  let(:turbo_headers) { { "ACCEPT" => "text/vnd.turbo-stream.html" } }
  let(:last_day) { Time.zone.local(2026, 7, 31, 12) }

  before do
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
    create(:classroom_membership, classroom: classroom, user: student, role: "student")
    create(:classroom_membership, classroom: classroom, user: other_student, role: "student")
    sign_in teacher
  end

  def reward_frame_id(period, period_start_on)
    dom_id(classroom, :"compliment_reward_#{period}_#{period_start_on}")
  end

  def select_reward(period)
    post select_compliment_reward_classroom_path(classroom), params: { period: period }, headers: turbo_headers
    expect(response).to have_http_status(:ok)
    classroom.compliment_reward_selections.find_by!(period: period)
  end

  it "shows independent selection buttons only on permitted days and for enabled periods" do
    travel_to Time.zone.local(2026, 7, 29, 12) do
      get classroom_path(classroom)
      expect(response.body).not_to include("주간 칭찬 보상", "월간 칭찬 보상")

      %w[weekly monthly].each do |period|
        post select_compliment_reward_classroom_path(classroom), params: { period: period }, as: :json
        expect(response).to have_http_status(:forbidden)
      end
    end

    travel_to last_day do
      get classroom_path(classroom)
      document = Nokogiri::HTML(response.body)
      reward_buttons = document.css('button[aria-controls^="compliment_reward_"]')
      expect(reward_buttons.map { |button| button.text.squish }).to eq([ "주간 칭찬 보상", "월간 칭찬 보상" ])
      expect(reward_buttons.map { |button| button.ancestors("form").first["data-turbo-confirm"] }).to all(be_nil)
      expect(response.body).not_to include("이번 주 칭찬왕", "이번 달 칭찬왕")

      classroom.update!(monthly_compliment_reward_enabled: false)
      get classroom_path(classroom)
      expect(response.body).to include("주간 칭찬 보상")
      expect(response.body).not_to include("월간 칭찬 보상")

      post select_compliment_reward_classroom_path(classroom), params: { period: "monthly" }, as: :json
      expect(response).to have_http_status(:not_found)
    end

    expect(classroom.compliment_reward_selections).to be_empty
  end

  it "finalizes the entire selection and immediately replaces the reward card and button" do
    travel_to last_day do
      create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: last_day)
      create(:compliment, classroom: classroom, giver: teacher, receiver: other_student, given_at: last_day)

      expect {
        post select_compliment_reward_classroom_path(classroom),
          params: { period: "weekly", student_ids: [ student.id ] }, headers: turbo_headers
      }.to change(ComplimentRewardSelection, :count).by(1)

      selection = classroom.compliment_reward_selections.sole
      frame_id = reward_frame_id("weekly", selection.period_start_on)
      fragment = Nokogiri::HTML.fragment(response.body)
      expect(response).to have_http_status(:ok)
      expect(selection.selected_student_ids).to contain_exactly(student.id, other_student.id)
      button = fragment.at_css(%(turbo-stream[target="#{frame_id}_button"] button))
      expect(button.text.squish).to eq("주간 칭찬 보상")
      expect(button.ancestors("form").first.key?("data-turbo-confirm")).to be(false)
      card = fragment.at_css("##{frame_id}")
      expect(card.text).to include("학급 평균 1회", student.name, other_student.name)
      expect(card.text).not_to include("선정 완료", "기간 시작일", selection.period_start_on.iso8601)
      expect(card.css("form").size).to eq(2)

      expect {
        post select_compliment_reward_classroom_path(classroom), params: { period: "weekly" }, headers: turbo_headers
      }.not_to change(ComplimentRewardSelection, :count)
      expect(response).to have_http_status(:ok)
    end
  end

  it "does not finalize an empty selection or expose coupon draw buttons" do
    travel_to last_day do
      expect {
        post select_compliment_reward_classroom_path(classroom), params: { period: "weekly" }, headers: turbo_headers
      }.not_to change(ComplimentRewardSelection, :count)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("선정할 학생이 없습니다.")
      expect(response.body).not_to include("쿠폰 뽑기")
    end
  end

  it "rejects a student or a teacher without a classroom assignment from finalizing a reward" do
    travel_to last_day do
      [ student, create(:user, :teacher) ].each do |actor|
        sign_in actor
        expect {
          post select_compliment_reward_classroom_path(classroom), params: { period: "weekly" }, as: :json
        }.not_to change(ComplimentRewardSelection, :count)
        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  it "allows the same student to receive all three kings and both rewards independently" do
    classroom.update!(weekly_compliment_king_enabled: true, monthly_compliment_king_enabled: true)
    create(:coupon_template, created_by: teacher, weight: 100, active: true)

    travel_to last_day do
      create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: last_day)
      weekly = select_reward("weekly")
      monthly = select_reward("monthly")

      %w[daily weekly monthly].each do |period|
        post draw_coupon_classroom_path(classroom),
          params: { basis: period, mode: "#{period}_top", user_id: student.id }, as: :json
        expect(response).to have_http_status(:created)
      end

      [ weekly, monthly ].each do |selection|
        post draw_coupon_classroom_path(classroom),
          params: { basis: selection.period, mode: selection.basis_tag, selection_id: selection.id, user_id: student.id }, headers: turbo_headers
        expect(response).to have_http_status(:ok)
        fragment = Nokogiri::HTML.fragment(response.body)
        card = fragment.at_css("##{reward_frame_id(selection.period, selection.period_start_on)}")
        expect(card.at_css('button[disabled]')).to be_present
        expect(card.text).to include("발급됨")
        expect(response.body).to include("coupon-animation")
      end

      expect(UserCoupon.where(user: student, classroom: classroom).pluck(:basis_tag)).to contain_exactly(
        "daily_top", "weekly_top", "monthly_top", "weekly_reward", "monthly_reward"
      )
      expect(CouponEvent.where(classroom: classroom, action: "issued").count).to eq(5)
    end
  end

  it "honors the finalized result after cancellation and rejects unselected or duplicate draws" do
    create(:coupon_template, created_by: teacher, weight: 100, active: true)

    travel_to last_day do
      student.update!(points: 1)
      compliment = create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: last_day)
      params = { basis: "weekly", mode: "weekly_reward", user_id: student.id }
      post draw_coupon_classroom_path(classroom), params: params, as: :json
      expect(response).to have_http_status(:unprocessable_content)

      selection = select_reward("weekly")
      expect(Compliment.cancel_latest_today!(classroom: classroom, receiver_id: student.id, compliment_id: compliment.id)).to eq(:cancelled)
      create(:compliment, classroom: classroom, giver: teacher, receiver: other_student, given_at: last_day)
      params[:selection_id] = selection.id
      post draw_coupon_classroom_path(classroom), params: params.merge(user_id: other_student.id), as: :json
      expect(response).to have_http_status(:forbidden)

      post draw_coupon_classroom_path(classroom), params: params, as: :json
      expect(response).to have_http_status(:created)
      UserCoupon.find_by!(user: student, basis_tag: "weekly_reward").use!

      expect {
        post draw_coupon_classroom_path(classroom), params: params, as: :json
      }.not_to change(UserCoupon, :count)
      expect(response).to have_http_status(:conflict)

      classroom.update!(weekly_compliment_reward_enabled: false)
      post draw_coupon_classroom_path(classroom), params: params, as: :json
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it "preserves finalized selections and issued coupons but blocks unpaid rewards after the last school day" do
    create(:coupon_template, created_by: teacher, weight: 100, active: true)
    selection_day = Time.zone.local(2026, 10, 30, 12)
    selections = []
    travel_to selection_day do
      [ student, other_student ].each do |recipient|
        create(:compliment, classroom: classroom, giver: teacher, receiver: recipient, given_at: selection_day)
      end
      selections = %w[weekly monthly].map { |period| select_reward(period) }
      selections.each do |selection|
        post draw_coupon_classroom_path(classroom), params: {
          basis: selection.period, mode: selection.basis_tag, selection_id: selection.id, user_id: student.id
        }, as: :json
        expect(response).to have_http_status(:created)
      end
    end

    original_selections = selections.map(&:attributes)
    issued_coupons = UserCoupon.where(classroom: classroom, user: student).order(:id).map(&:attributes)
    expect(issued_coupons.size).to eq(2)

    # October 31 is still in both the selected week and month, but is not a school day.
    travel_to selection_day + 1.day do
      get classroom_path(classroom)
      expect(response.body).not_to include("주간 칭찬 보상", "월간 칭찬 보상")

      selections.each do |selection|
        post select_compliment_reward_classroom_path(classroom),
          params: { period: selection.period, selection_id: selection.id }, as: :json
        expect(response).to have_http_status(:forbidden)

        post draw_coupon_classroom_path(classroom), params: {
          basis: selection.period, mode: selection.basis_tag, selection_id: selection.id, user_id: other_student.id
        }, as: :json
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    # A new valid school day for a later period cannot reopen either old selection.
    next_selection_days = { "weekly" => Time.zone.local(2026, 11, 6, 12), "monthly" => Time.zone.local(2026, 11, 30, 12) }
    selections.each do |selection|
      travel_to next_selection_days.fetch(selection.period) do
        get classroom_path(classroom)
        expect(response.body).not_to include(reward_frame_id(selection.period, selection.period_start_on))

        post select_compliment_reward_classroom_path(classroom),
          params: { period: selection.period, selection_id: selection.id }, as: :json
        expect(response).to have_http_status(:forbidden)

        post draw_coupon_classroom_path(classroom), params: {
          basis: selection.period, mode: selection.basis_tag, selection_id: selection.id, user_id: other_student.id
        }, as: :json
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    expect(selections.map { |selection| selection.reload.attributes }).to eq(original_selections)
    expect(classroom.compliment_reward_selections.count).to eq(2)
    expect(UserCoupon.where(classroom: classroom).order(:id).map(&:attributes)).to eq(issued_coupons)
  end
end
