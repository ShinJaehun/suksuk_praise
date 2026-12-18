require "rails_helper"

RSpec.describe "Classroom student dashboards", type: :request do
  include ActionView::RecordIdentifier
  include ActiveSupport::Testing::TimeHelpers

  let(:classroom) { create(:classroom, name: "대상 교실") }
  let(:student) { create(:user, :student, name: "대상 학생", student_pin: "1234") }
  let(:teacher) { create(:user, :teacher) }

  before do
    create(:classroom_membership, classroom: classroom, user: student, role: "student")
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
  end

  it "shows a target student's weekly dashboard to the classroom teacher" do
    travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
      create(
        :compliment,
        classroom: classroom,
        receiver: student,
        given_at: Time.zone.local(2026, 4, 6, 10, 0, 0)
      )
      create(
        :user_coupon,
        classroom: classroom,
        user: student,
        issuance_basis: "manual",
        issued_at: Time.zone.local(2026, 4, 7, 10, 0, 0)
      )
      sign_in teacher

      get dashboard_classroom_student_path(classroom, student)
    end

    expect(response).to have_http_status(:ok)
    document = Nokogiri::HTML(response.body)
    expect(response.body).to include(student.name)
    expect(response.body).to include(classroom.name)
    expect(response.body).to include("한눈에 보기")
    profile_card = document.at_css("[data-student-profile-card]")
    assignment_link = profile_card.at_css("a[data-turbo-frame='_top']")
    assignment_uri = URI.parse(assignment_link["href"])
    expect(assignment_link.text).to include("쿠폰 지급")
    expect(assignment_uri.path).to eq(classroom_student_path(classroom, student))
    expect(Rack::Utils.parse_nested_query(assignment_uri.query)).to include("open_coupon_assignment" => "1")
    expect(assignment_uri.fragment).to eq(dom_id(student, :coupon_assignment))
    expect(response.body).not_to include("쿠폰 뽑기")
    expect(response.body).not_to include("선택한 쿠폰 지급")
    expect(response.body).to include("2026.04.06 ~ 2026.04.10")
    expect(document.at_css('[data-summary="weekly-praise"]')["data-count"]).to eq("1")
    expect(document.at_css('[data-summary="weekly-issued-coupons"]')["data-count"]).to eq("1")
    expect(document.at_css('svg[aria-label="월요일부터 금요일까지 받은 칭찬과 쿠폰 활동 그래프"]')).to be_present
    expect(document.at_css('a[aria-label="이전 주 보기"]')["href"]).to eq(
      dashboard_classroom_student_path(classroom, student, week_offset: -1)
    )
    dashboard_navigation = document.at_css(%(a[href="#{dashboard_classroom_student_path(classroom, student)}"]))
    expect(dashboard_navigation["class"]).to include("border-blue-500")
  end

  it "supports week_offset for the target student dashboard" do
    sign_in teacher

    travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
      get dashboard_classroom_student_path(classroom, student), params: { week_offset: -1 }
    end

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("2026.03.30 ~ 2026.04.03")
  end

  it "navigates the student's calendar across months and keeps the selected metric" do
    sign_in teacher
    path = dashboard_classroom_student_path(classroom, student)
    create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2024, 2, 29, 23, 59))
    create(:user_coupon, classroom: classroom, user: student, issued_at: Time.zone.local(2024, 3, 15))

    travel_to Time.zone.local(2024, 3, 31, 10) do
      get path
      document = Nokogiri::HTML(response.body)
      expect(document.at_css("[data-calendar-metric]")).to be_nil
      monthly_link = document.css('nav[aria-label="조회 기간 선택"] a').find { |link| link.text == "월간" }
      get monthly_link["href"]
      expect(response.body).to include("2024년 3월", "한 달 동안 받은 칭찬")
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('[data-summary="total-praise"]')["data-count"]).to eq("1")
      expect(document.at_css('[data-summary="held-coupons"]')["data-count"]).to eq("1")
      navigation = document.at_css('nav[aria-label="조회 기간 이동"]')
      expect(navigation.css("button[disabled]").map(&:text)).to contain_exactly("이번 달", "다음 달")

      get navigation.css("a").find { |link| link.text == "이전 달" }["href"]
      document = Nokogiri::HTML(response.body)
      expect(response.body).to include("2024년 2월")
      expect(document.at_css('[data-calendar-date="2024-02-29"]')["data-activity-count"]).to eq("1")
      expect(document.at_css('[data-summary="total-praise"]')["data-count"]).to eq("1")
      expect(document.at_css('[data-summary="held-coupons"]')["data-count"]).to eq("1")
      issued_link = document.at_css('nav[aria-label="달력 지표 선택"] a[href*="metric=issued"]')
      expect(issued_link["href"]).to eq(dashboard_classroom_student_path(classroom, student, period: "month", month_offset: -1, metric: "issued"))

      get issued_link["href"]
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('[data-calendar-metric="issued"]').css("circle")).to be_empty
      navigation = document.at_css('nav[aria-label="조회 기간 이동"]')
      next_month = navigation.css("a").find { |link| link.text == "다음 달" }
      current_month = navigation.css("a").find { |link| link.text == "이번 달" }
      expect(next_month["href"]).to eq(current_month["href"])

      get next_month["href"]
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('[data-calendar-metric="issued"] [data-calendar-date="2024-03-15"]')["data-activity-count"]).to eq("1")
      get document.css('nav[aria-label="조회 기간 선택"] a').find { |link| link.text == "주간" }["href"]
      expect(response.body).to include("2024.03.25 ~ 2024.03.29")
    end
  end

  it "falls back to the current month for future or invalid offsets and the default metric" do
    sign_in teacher

    travel_to Time.zone.local(2026, 4, 15, 10) do
      [ "1", "-2.5", [ "-1" ], "-121", "-#{'9' * 500}" ].each do |offset|
        get dashboard_classroom_student_path(classroom, student),
          params: { period: "month", month_offset: offset, metric: "invalid" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("2026년 4월")
        expect(Nokogiri::HTML(response.body).at_css('[data-calendar-metric="compliments"]')).to be_present
      end
    end
  end

  it "uses the same scoped monthly counts for the teacher and the signed-in student" do
    past_classroom = create(:classroom)
    other_student = create(:user, :student)
    create(:classroom_membership, classroom: past_classroom, user: student, role: "student", status: "inactive")
    create(:classroom_membership, classroom: classroom, user: other_student, role: "student")
    create(:public_holiday, date: Date.new(2026, 4, 11), name: "기념 공휴일")
    create(:school_closure, school: classroom.school, name: "봄 휴업일", starts_on: Date.new(2026, 4, 11), ends_on: Date.new(2026, 4, 12))
    create(:school_closure, school: past_classroom.school, name: "다른 학교 휴업일", starts_on: Date.new(2026, 4, 11), ends_on: Date.new(2026, 4, 12))

    march_end = Time.zone.local(2026, 3, 31, 23, 59)
    saturday = Time.zone.local(2026, 4, 11, 0, 30)
    sunday = Time.zone.local(2026, 4, 12, 23, 59)
    today = Time.zone.local(2026, 4, 15, 10)
    tomorrow = Time.zone.local(2026, 4, 16)
    [ march_end, saturday, sunday, today, tomorrow ].each do |time|
      create(:compliment, classroom: classroom, receiver: student, given_at: time)
    end
    create(:user_coupon, classroom: classroom, user: student, status: :used, issued_at: march_end, used_at: sunday)
    create(:user_coupon, classroom: classroom, user: student, status: :used, issued_at: saturday, used_at: today)
    create(:user_coupon, classroom: classroom, user: student, issued_at: sunday)
    create(:user_coupon, classroom: classroom, user: student, status: :used, issued_at: tomorrow, used_at: tomorrow)
    [ [ past_classroom, student ], [ classroom, other_student ] ].each do |target_classroom, receiver|
      create(:compliment, classroom: target_classroom, receiver: receiver, given_at: saturday)
      create(:user_coupon, classroom: target_classroom, user: receiver, status: :used, issued_at: saturday, used_at: sunday)
      create(:user_coupon, classroom: target_classroom, user: receiver, issued_at: sunday)
    end

    teacher_path = dashboard_classroom_student_path(classroom, student)
    metrics = {
      "compliments" => [ "praise", %w[2026-04-11 2026-04-12 2026-04-15] ],
      "issued" => [ "issued-coupons", %w[2026-04-11 2026-04-12] ],
      "used" => [ "used-coupons", %w[2026-04-12 2026-04-15] ]
    }

    travel_to today do
      sign_in teacher
      [ teacher_path, dashboard_path ].each do |path|
        if path == dashboard_path
          sign_out teacher
          post public_student_login_path(student_login_token: classroom.student_login_token),
            params: { student_id: student.id, student_pin: "1234" }
        end
        metrics.each do |metric, (summary_key, dates)|
          get path, params: { period: "month", metric: metric }
          expect(response).to have_http_status(:ok)
          document = Nokogiri::HTML(response.body)
          expect(document.css('nav[aria-label="조회 기간 선택"] a[aria-current="page"]').map(&:text)).to eq([ "월간" ])
          expect(document.css('nav[aria-label="달력 지표 선택"] a[aria-current="page"]').map(&:text)).to eq([ I18n.t("dashboard.comparison.#{metric}") ])
          calendar = document.at_css(%([data-calendar-metric="#{metric}"]))
          expect(calendar.css("th").map(&:text)).to eq(%w[일 월 화 수 목 금 토])
          days_with_activity = calendar.css("[data-activity-count]").select { |day| day["data-activity-count"].to_i.positive? }
          expect(days_with_activity.map { |day| day["data-calendar-date"] }).to eq(dates)
          expect(days_with_activity.map { |day| day["data-activity-count"] }).to all(eq("1"))
          expect(days_with_activity.sum { |day| day["data-activity-count"].to_i }).to eq(
            document.at_css(%([data-summary="monthly-#{summary_key}"]))["data-count"].to_i
          )
          expect(document.at_css('[data-summary="total-praise"]')["data-count"]).to eq("5")
          expect(document.at_css('[data-summary="held-coupons"]')["data-count"]).to eq("1")
          expect(calendar.at_css('[data-calendar-date="2026-03-31"]')["data-activity-count"]).to be_nil
          expect(calendar.at_css('[data-calendar-date="2026-04-16"]')["data-activity-count"]).to be_nil
          holiday = calendar.at_css('[data-calendar-date="2026-04-11"]')
          expect(holiday.at_css('.sr-only').text).to include("기념 공휴일", "봄 휴업일")
          expect(holiday.at_css('[aria-hidden="true"]').text).to include("기념 공휴일", "봄 휴업일")
          expect(calendar.text).not_to include("다른 학교 휴업일")
          expect(document.at_css("[data-graph-weekday]")).to be_nil
        end
      end
    end
  end

  it "allows an admin to view a target student dashboard" do
    sign_in create(:user, :admin)

    get dashboard_classroom_student_path(classroom, student)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(student.name)
  end

  it "allows the student to view their own target dashboard" do
    sign_in student

    get dashboard_classroom_student_path(classroom, student)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("한눈에 보기")
    expect(response.body).not_to include("학생 정보·PIN 수정")
    expect(response.body).not_to include("쿠폰 지급")
    expect(response.body).not_to include("쿠폰 뽑기")
    expect(response.body).not_to include("선택한 쿠폰 지급")
  end

  it "rejects another student" do
    other_student = create(:user, :student)
    create(:classroom_membership, classroom: classroom, user: other_student, role: "student")
    sign_in other_student

    get dashboard_classroom_student_path(classroom, student)

    expect(response).to redirect_to(root_path)
  end

  it "rejects a teacher outside the classroom" do
    sign_in create(:user, :teacher)

    get dashboard_classroom_student_path(classroom, student)

    expect(response).to redirect_to(root_path)
  end

  it "enforces the URL classroom boundary for a student with an inactive past membership" do
    past_classroom = create(:classroom, school: classroom.school)
    classroom.classroom_memberships.find_by!(user: student, role: "student").update!(status: "active")
    create(:classroom_membership, classroom: past_classroom, user: student, role: "student", status: "inactive")

    sign_in teacher
    get dashboard_classroom_student_path(past_classroom, student)
    expect(response).to redirect_to(root_path)

    past_teacher = create(:user, :teacher)
    create(:classroom_membership, classroom: past_classroom, user: past_teacher, role: "teacher")
    sign_in past_teacher
    get dashboard_classroom_student_path(past_classroom, student)
    expect(response).to have_http_status(:ok)

    travel_to Time.zone.local(2026, 4, 15, 10) do
      create(:compliment, classroom: past_classroom, receiver: student, given_at: Time.zone.local(2026, 4, 4, 10))
      get dashboard_classroom_student_path(past_classroom, student), params: { period: "month" }
      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).at_css('[data-calendar-date="2026-04-04"]')["data-activity-count"]).to eq("1")

      sign_in create(:user, :admin)
      get dashboard_classroom_student_path(past_classroom, student), params: { period: "month" }
      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).at_css('[data-summary="monthly-praise"]')["data-count"]).to eq("1")
    end

    manager = create(:user, :teacher)
    create(:school_membership, :manager, school: past_classroom.school, user: manager)
    sign_in manager
    get dashboard_classroom_student_path(past_classroom, student)
    expect(response).to redirect_to(root_path)

    sign_in student
    get dashboard_classroom_student_path(classroom, student)
    expect(response).to have_http_status(:ok)
    get dashboard_classroom_student_path(past_classroom, student), params: { period: "month" }
    expect(response).to have_http_status(:not_found)
  end
end
