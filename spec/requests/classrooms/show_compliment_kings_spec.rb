require "rails_helper"

RSpec.describe "Classrooms compliment kings", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ActionView::RecordIdentifier

  describe "GET /classrooms/:id" do
    let(:classroom) { create(:classroom) }
    let(:teacher) { create(:user, :teacher) }
    let(:student) { create(:user, :student) }
    let!(:teacher_membership) { create(:classroom_membership, user: teacher, classroom: classroom, role: "teacher") }
    let!(:student_membership) { create(:classroom_membership, user: student, classroom: classroom, role: "student") }

    before do
      sign_in teacher
    end

    def refresh_button_for(document, period)
      frame_id = dom_id(classroom, :"compliment_king_#{period}")
      action = refresh_compliment_king_classroom_path(classroom, period: period)

      document.css("form").find { |form|
        form["action"] == action &&
          form.at_css(%(button[aria-controls="#{frame_id}"]))
      }&.at_css(%(button[aria-controls="#{frame_id}"]))
    end

    it "shows only enabled period buttons on initial load" do
      create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: Time.zone.local(2026, 4, 7, 10, 0, 0))
      expect(ComplimentKings::Pick).not_to receive(:call)

      get classroom_path(classroom)

      document = Nokogiri::HTML(response.body)

      expect(response).to have_http_status(:ok)
      expect(refresh_button_for(document, "daily")).to be_present
      expect(refresh_button_for(document, "weekly")).to be_nil
      expect(refresh_button_for(document, "monthly")).to be_nil
      expect(response.body).not_to include("쿠폰 뽑기")
      expect(response.body).not_to include("선택한 쿠폰 지급")
      expect(response.body).to include("href=\"#{classroom_student_path(classroom, student)}\"")
    end

    it "shows the weekly king button only when weekly is enabled" do
      classroom.update!(weekly_compliment_king_enabled: true)
      create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: Time.zone.local(2026, 4, 7, 10, 0, 0))

      travel_to Time.zone.local(2026, 4, 10, 10, 0, 0) do
        get classroom_path(classroom)
      end

      document = Nokogiri::HTML(response.body)

      expect(refresh_button_for(document, "daily")).to be_present
      expect(refresh_button_for(document, "weekly")).to be_present
      expect(refresh_button_for(document, "monthly")).to be_nil
    end

    it "shows the monthly king button only when monthly is enabled" do
      classroom.update!(monthly_compliment_king_enabled: true)
      create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: Time.zone.local(2026, 4, 7, 10, 0, 0))

      travel_to Time.zone.local(2026, 4, 30, 10, 0, 0) do
        get classroom_path(classroom)
      end

      document = Nokogiri::HTML(response.body)

      expect(refresh_button_for(document, "daily")).to be_present
      expect(refresh_button_for(document, "weekly")).to be_nil
      expect(refresh_button_for(document, "monthly")).to be_present
    end

    it "renders compliment king toggle wiring for each enabled period" do
      classroom.update!(weekly_compliment_king_enabled: true, monthly_compliment_king_enabled: true)

      travel_to Time.zone.local(2026, 7, 31, 10, 0, 0) do
        get classroom_path(classroom)
      end

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('[data-controller~="compliment-king-toggle"]')).to be_present

      %w[daily weekly monthly].each do |period|
        frame_id = dom_id(classroom, :"compliment_king_#{period}")
        button = refresh_button_for(document, period)
        frame = document.at_css(%(turbo-frame##{frame_id}))

        expect(button).to be_present
        expect(button["aria-expanded"]).to eq("false")
        expect(button.ancestors("form").first["data-action"]).to eq("submit->compliment-king-toggle#submit")
        expect(frame).to be_present
        expect(frame.key?("hidden")).to eq(true)
      end
    end

    it "hides weekly and monthly refresh buttons before the last school day without adding guidance text" do
      classroom.update!(weekly_compliment_king_enabled: true, monthly_compliment_king_enabled: true)

      travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
        get classroom_path(classroom)
      end

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(refresh_button_for(document, "daily")).to be_present
      expect(refresh_button_for(document, "weekly")).to be_nil
      expect(refresh_button_for(document, "monthly")).to be_nil
      expect(response.body).not_to include("마지막 운영일")
      expect(response.body).not_to include("오늘은 휴일입니다")
    end

    it "keeps the daily refresh button visible on a school closure" do
      create(:school_closure, school: classroom.school, starts_on: Date.new(2026, 4, 8), ends_on: Date.new(2026, 4, 8))

      travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
        get classroom_path(classroom)
      end

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(refresh_button_for(document, "daily")).to be_present
    end

    it "shows today's compliments and held coupons for the current classroom on each student card" do
      student.update!(points: 9)
      zero_student = create(:user, :student)
      create(:classroom_membership, user: zero_student, classroom: classroom)
      past_classroom = create(:classroom, school: classroom.school)
      create(:classroom_membership, user: student, classroom: past_classroom, status: "inactive")

      pending_coupon = create(:user_coupon, user: student, classroom: classroom)
      create(:coupon_use_request, user_coupon: pending_coupon)
      inactive_template = create(:coupon_template, active: false, weight: 0)
      create(:user_coupon, user: student, classroom: classroom, coupon_template: inactive_template,
        issued_at: Time.zone.local(2026, 4, 6, 10, 0, 0))
      create(:user_coupon, user: student, classroom: classroom, status: :used,
        issued_at: Time.zone.local(2026, 4, 5, 10, 0, 0))
      create(:user_coupon, user: student, classroom: past_classroom)

      travel_to Time.zone.local(2026, 4, 7, 10, 0, 0) do
        create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: 1.day.ago)
        create(:compliment, classroom: classroom, giver: teacher, receiver: student, given_at: Time.current)

        get classroom_path(classroom)
      end

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(document.at_css("##{dom_target(classroom, student, :today_compliment_count)}").text.squish).to eq("칭찬 1")
      expect(document.at_css("##{dom_target(classroom, student, :held_coupon_count)}").text.squish).to eq("쿠폰 2")
      expect(document.at_css("##{dom_target(classroom, zero_student, :today_compliment_count)}").text.squish).to eq("칭찬 0")
      expect(document.at_css("##{dom_target(classroom, zero_student, :held_coupon_count)}").text.squish).to eq("쿠폰 0")

      student_card = document.at_css(%([data-student-card][data-student-id="#{student.id}"]))
      expect(student_card.at_css(%(a[href="#{classroom_student_path(classroom, student)}"]))["data-turbo"]).to eq("false")
      expect(student_card.at_css(%(form[action="#{classroom_compliments_path(classroom)}"] button)).text.squish)
        .to eq(I18n.t("ui.buttons.compliment"))
    end

    it "keeps held coupon counts private from a school manager without a classroom assignment" do
      manager = create(:user, :teacher)
      create(:school_membership, :manager, school: classroom.school, user: manager)
      create(:user_coupon, user: student, classroom: classroom)
      sign_in manager

      get classroom_path(classroom)

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(document.at_css("##{dom_target(classroom, student, :today_compliment_count)}")).to be_present
      expect(document.at_css("##{dom_target(classroom, student, :held_coupon_count)}")).to be_nil
    end

    it "shows active students and hides inactive students on the classroom page" do
      inactive_student = create(:user, :student, name: "비활성 학생")
      create(:classroom_membership, user: inactive_student, classroom: classroom, role: "student", status: "inactive")

      get classroom_path(classroom)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(student.name)
      expect(response.body).not_to include(inactive_student.name)
    end
  end
end
