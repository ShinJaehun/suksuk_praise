require 'rails_helper'

RSpec.describe 'Dashboards', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:admin) { create(:user, :admin) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student, student_pin: '1234') }

  describe 'GET /dashboard' do
    it 'redirects guests to sign in' do
      get dashboard_path

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'shows the admin school filter before any analysis' do
      first_school = create(:school, name: '가 학교')
      second_school = create(:school, name: '나 학교')
      sign_in admin

      get dashboard_path

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('#dashboard-school-filter')).to be_present
      expect(document.at_css('#dashboard-analysis-filter')).to be_nil
      expect(response.body).to include('한눈에 보기')
      expect(response.body).not_to include('전체 교실 수')
      expect(document.css('#school_id option').map(&:text)).to eq([
                                                                    '학교를 선택해 주세요',
                                                                    first_school.name,
                                                                    second_school.name
                                                                  ])
      expect(response.body).to include('분석할 학교와 학급을 선택해 주세요.')
    end

    it 'limits the admin classroom filter and analysis to the selected school' do
      first_school = create(:school, name: '가 학교')
      second_school = create(:school, name: '나 학교')
      first_classroom = create(:classroom, school: first_school, name: '가 학급')
      second_classroom = create(:classroom, school: second_school, name: '나 학급')
      student = create(:user, :student, name: '가 학생')
      create(:classroom_membership, classroom: first_classroom, user: student, role: 'student')
      sign_in admin

      get dashboard_path, params: { school_id: first_school.id }

      document = Nokogiri::HTML(response.body)
      expect(document.at_css('#dashboard-analysis-filter')).to be_present
      expect(document.css('#classroom_id option').map(&:text)).to include(first_classroom.name)
      expect(document.css('#classroom_id option').map(&:text)).not_to include(second_classroom.name)

      get dashboard_path, params: { school_id: first_school.id, classroom_id: first_classroom.id }

      student_row = Nokogiri::HTML(response.body).at_css(%([data-student-id="#{student.id}"]))
      expect(student_row).to be_present
      expect(student_row.at_css('img')['alt']).to eq("#{student.name} avatar")
      expect(student_row.text).to include(student.name, '0회')
      expect(response.body).to include(student.name)
      expect(response.body).not_to include(second_classroom.name)
    end

    it 'shows every classroom in the manager school without a school filter' do
      school = create(:school)
      other_school = create(:school)
      manager = create(:user, :teacher)
      assigned = create(:classroom, school: school, name: '담당 학급')
      unassigned = create(:classroom, school: school, name: '미담당 학급')
      outside = create(:classroom, school: other_school, name: '다른 학교 학급')
      create(:school_membership, :manager, school: school, user: manager)
      create(:classroom_membership, classroom: assigned, user: manager, role: 'teacher')
      sign_in manager

      get dashboard_path

      document = Nokogiri::HTML(response.body)
      options = document.css('#classroom_id option').map(&:text)
      expect(document.at_css('#dashboard-school-filter')).to be_nil
      expect(response.body).to include('한눈에 보기')
      expect(options).to include(assigned.name, unassigned.name)
      expect(options).not_to include(outside.name)

      get dashboard_path, params: { classroom_id: unassigned.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(unassigned.name)
    end

    it 'shows only assigned classrooms to teachers and auto-selects a single classroom' do
      school = create(:school)
      assigned_classroom = create(:classroom, school: school, name: '담당 교실')
      other_classroom = create(:classroom, school: school, name: '다른 교실')
      create(:school_membership, school: school, user: teacher)
      create(:classroom_membership, classroom: assigned_classroom, user: teacher, role: 'teacher')
      sign_in teacher

      get dashboard_path

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('#dashboard-school-filter')).to be_nil
      expect(response.body).to include('한눈에 보기')
      expect(response.body).not_to include('새 메시지')
      expect(response.body).to include(assigned_classroom.name)
      expect(response.body).not_to include(other_classroom.name)
      expect(document.at_css('#classroom_id option[selected]')['value']).to eq(assigned_classroom.id.to_s)
    end

    it 'asks a teacher with multiple assigned classrooms to choose one' do
      school = create(:school)
      first = create(:classroom, school: school, name: '첫 학급')
      second = create(:classroom, school: school, name: '둘째 학급')
      create(:classroom_membership, classroom: first, user: teacher, role: 'teacher')
      create(:classroom_membership, classroom: second, user: teacher, role: 'teacher')
      sign_in teacher

      get dashboard_path

      expect(response.body).to include('분석할 학급을 선택해 주세요.')
      expect(Nokogiri::HTML(response.body).at_css('[data-chart-metric]')).to be_nil
    end

    it 'returns not found for a numeric classroom outside the policy scope' do
      assigned_classroom = create(:classroom)
      other_classroom = create(:classroom)
      create(:classroom_membership, classroom: assigned_classroom, user: teacher, role: 'teacher')
      sign_in teacher

      get dashboard_path, params: { classroom_id: other_classroom.id }

      expect(response).to have_http_status(:not_found)
    end

    it 'falls back invalid period and metric values to week and compliments' do
      classroom = create(:classroom)
      student = create(:user, :student)
      create(:classroom_membership, classroom: classroom, user: teacher, role: 'teacher')
      create(:classroom_membership, classroom: classroom, user: student, role: 'student')
      sign_in teacher

      travel_to Time.zone.local(2026, 7, 15, 10) do
        get dashboard_path, params: { period: 'year', metric: 'ranking' }
      end

      document = Nokogiri::HTML(response.body)
      expect(document.at_css('#period option[selected]')['value']).to eq('week')
      expect(document.at_css('[data-chart-metric="compliments"]')).to be_present
      issued_link = document.at_css('a[href*="metric=issued"]')
      expect(issued_link['href']).to include("classroom_id=#{classroom.id}", 'period=week', 'metric=issued')
    end

    it 'uses monday through today for week and the first through today for month' do
      classroom = create(:classroom)
      student = create(:user, :student)
      create(:classroom_membership, classroom: classroom, user: teacher, role: 'teacher')
      create(:classroom_membership, classroom: classroom, user: student, role: 'student')
      sign_in teacher

      travel_to Time.zone.local(2026, 7, 15, 10) do
        get dashboard_path
        expect(response.body).to include('7월 13일 ~ 7월 15일')
        document = Nokogiri::HTML(response.body)
        expect(document.at_css('#period option[selected]').text).to eq('주간')
        expect(document.at_css('[data-calendar-metric]')).to be_nil

        get dashboard_path, params: { period: 'month' }
        expect(response.body).to include('7월 1일 ~ 7월 15일')
        document = Nokogiri::HTML(response.body)
        expect(document.at_css('#period option[selected]').text).to eq('월간')
        expect(document.at_css('[data-calendar-metric]')).to be_nil
        expect(document.at_css('[data-chart-metric="compliments"]')).to be_present
      end
    end

    it "shows the selected period's class average and colors only the compliment bar excess" do
      school = create(:school)
      classroom = create(:classroom, school: school)
      first = create(:user, :student)
      second = create(:user, :student)
      zero = create(:user, :student)
      [ first, second, zero ].each do |member|
        create(:classroom_membership, classroom: classroom, user: member, role: "student")
      end

      [
        [ first, Time.zone.local(2026, 7, 13, 10), 2 ],
        [ second, Time.zone.local(2026, 7, 14, 10), 1 ],
        [ first, Time.zone.local(2026, 7, 6, 10), 3 ],
        [ second, Time.zone.local(2026, 7, 7, 10), 1 ],
        [ first, Time.zone.local(2026, 6, 30, 10), 1 ]
      ].each do |recipient, date, count|
        count.times { create(:compliment, classroom: classroom, receiver: recipient, given_at: date) }
      end
      sign_in admin
      filters = { school_id: school.id, classroom_id: classroom.id, metric: "compliments" }

      travel_to Time.zone.local(2026, 7, 15, 10) do
        get dashboard_path, params: filters.merge(period: "week")

        document = Nokogiri::HTML(response.body)
        average = document.at_css('[data-summary="compliments-average"]')
        expect(average.text).to include("주간 평균", "1.00회")
        expect(document.at_css('[data-average-label]').text).to include("학급 평균 1.00회")
        expect(document.at_css('[data-average-line]')["style"]).to eq("left: 50.0%")
        first_bar = document.at_css(%([data-student-id="#{first.id}"]))
        expect(first_bar.at_css('[data-average-excess]')["style"]).to eq("width: 50.0%")
        expect(document.at_css(%([data-student-id="#{second.id}"] [data-average-excess]))).to be_nil
        expect(document.at_css(%([data-student-id="#{zero.id}"] [data-average-excess]))).to be_nil

        get dashboard_path, params: filters.merge(period: "week", period_offset: -1)

        document = Nokogiri::HTML(response.body)
        expect(document.at_css('[data-summary="compliments-average"]').text).to include("주간 평균", "1.33회")
        line_percent = document.at_css('[data-average-line]')["style"].delete_prefix("left: ").to_f
        expect(line_percent).to be_within(0.000001).of(100 * Rational(4, 9))
        excess_percent = document.at_css(%([data-student-id="#{first.id}"] [data-average-excess]))["style"].delete_prefix("width: ").to_f
        expect(excess_percent).to be_within(0.000001).of(100 * Rational(5, 9))

        get dashboard_path, params: filters.merge(period: "month")
        average = Nokogiri::HTML(response.body).at_css('[data-summary="compliments-average"]')
        expect(average.text).to include("월간 평균", "2.33회")

        get dashboard_path, params: filters.merge(period: "month", period_offset: -1)
        average = Nokogiri::HTML(response.body).at_css('[data-summary="compliments-average"]')
        expect(average.text).to include("월간 평균", "0.33회")
      end
    end

    it "shows a zero class average when there are no enrolled students" do
      classroom = create(:classroom)
      create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
      sign_in teacher

      get dashboard_path

      document = Nokogiri::HTML(response.body)
      expect(document.at_css('[data-summary="compliments-average"]').text).to include("주간 평균", "0.00회")
      expect(response.body).to include("분석할 학생이 없습니다.")
      expect(document.at_css('[data-chart-metric]')).to be_nil
    end

    it 'moves across the year boundary and includes Sunday in a past week' do
      classroom = create(:classroom)
      create(:classroom_membership, classroom: classroom, user: teacher, role: 'teacher')
      create(:classroom_membership, classroom: classroom, user: student, role: 'student')
      create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2026, 1, 4, 23, 59))
      create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2026, 1, 5, 0))
      sign_in teacher

      travel_to Time.zone.local(2026, 1, 5, 10) do
        get dashboard_path
        navigation = Nokogiri::HTML(response.body).at_css('nav[aria-label="조회 기간 이동"]')
        expect(navigation.css('button[disabled]').map(&:text)).to include('다음 주')

        get navigation.css('a').find { |link| link.text == '이전 주' }['href']
        expect(response.body).to include('2025년 12월 29일 ~ 2026년 1월 4일')
        document = Nokogiri::HTML(response.body)
        expect(document.at_css('[data-summary="compliments"]')['data-count']).to eq('1')

        next_week = document.css('nav[aria-label="조회 기간 이동"] a').find { |link| link.text == '다음 주' }
        get next_week['href']
        expect(response.body).to include('1월 5일 ~ 1월 5일')

        get dashboard_path, params: { period: 'month', period_offset: -1 }
        expect(response.body).to include('2025년 12월 1일 ~ 2025년 12월 31일')
      end
    end

    it 'handles future, malformed, and excessive period offsets' do
      classroom = create(:classroom)
      create(:classroom_membership, classroom: classroom, user: teacher, role: 'teacher')
      sign_in teacher

      travel_to Time.zone.local(2026, 7, 15, 10) do
        [ '1', '-2.5', [ '-1' ], '-121', "-#{'9' * 500}" ].each do |offset|
          get dashboard_path, params: { period: 'month', period_offset: offset }
          expect(response).to have_http_status(:ok)
          expect(response.body).to include('7월 1일 ~ 7월 15일')
        end

        get dashboard_path, params: { period: 'month', period_offset: '-120' }
        expect(response.body).to include('2016년 7월 1일 ~ 2016년 7월 31일')
        navigation = Nokogiri::HTML(response.body).at_css('nav[aria-label="조회 기간 이동"]')
        expect(navigation.at_css('button[disabled]').text).to eq('이전 달')
      end
    end

    it 'preserves school, classroom, period, and metric in admin navigation' do
      school = create(:school)
      classroom = create(:classroom, school: school)
      student = create(:user, :student)
      create(:classroom_membership, classroom: classroom, user: student, role: 'student')
      sign_in admin

      filters = {
        school_id: school.id,
        classroom_id: classroom.id,
        period: 'month'
      }
      travel_to Time.zone.local(2024, 3, 31, 10) do
        get dashboard_path, params: filters.merge(metric: 'used')
        document = Nokogiri::HTML(response.body)
        previous_month = document.css('nav[aria-label="조회 기간 이동"] a').find { |link| link.text == '이전 달' }
        expect(previous_month['href']).to eq(dashboard_path(**filters, metric: 'used', period_offset: -1))

        get previous_month['href']
        expect(response.body).to include('2월 1일 ~ 2월 29일')
        document = Nokogiri::HTML(response.body)
        expect(document.at_css('[data-calendar-metric]')).to be_nil
        expect(document.at_css('[data-chart-metric="used"]')).to be_present
        expect(document.at_css('[data-average-line]')).to be_nil
        expect(document.at_css('[data-average-excess]')).to be_nil
        expect(document.at_css('a[aria-current="page"]').text).to eq('쿠폰 사용')
        expect(document.at_css('#dashboard-analysis-filter [name="period_offset"]')).to be_nil

        issued_link = document.at_css('a[href*="metric=issued"]')
        expect(issued_link['href']).to eq(dashboard_path(**filters, metric: 'issued', period_offset: -1))
        get issued_link['href']
        document = Nokogiri::HTML(response.body)
        expect(document.at_css('[data-chart-metric="issued"]')).to be_present
        expect(document.at_css('[data-average-line]')).to be_nil

        navigation = document.at_css('nav[aria-label="조회 기간 이동"]')
        next_month = navigation.css('a').find { |link| link.text == '다음 달' }
        current_month = navigation.css('a').find { |link| link.text == '이번 달' }
        expect(current_month['href']).to eq(dashboard_path(**filters, metric: 'issued', period_offset: 0))

        get next_month['href']
        expect(response.body).to include('3월 1일 ~ 3월 31일')
        expect(Nokogiri::HTML(response.body).at_css('[data-chart-metric="issued"]')).to be_present

        get dashboard_path, params: filters.merge(metric: 'issued')
        expect(response.body).to include('3월 1일 ~ 3월 31일')
      end
    end

    it "shows the student's weekday activity for the active session classroom" do
      classroom = create(:classroom, name: '학생 교실')
      other_classroom = create(:classroom)
      other_student = create(:user, :student)
      create(:classroom_membership, classroom: classroom, user: student, role: 'student')
      create(:classroom_membership, classroom: other_classroom, user: student, role: 'student', status: 'inactive')
      create(:classroom_membership, classroom: classroom, user: other_student, role: 'student')

      travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
        create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2026, 4, 6, 10, 0, 0))
        create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2026, 4, 6, 11, 0, 0))
        6.times do |index|
          create(:compliment,
                 classroom: classroom,
                 receiver: student,
                 given_at: Time.zone.local(2026, 4, 6, 12 + index, 0, 0))
        end
        create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2026, 4, 8, 10, 0, 0))
        create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.local(2026, 4, 11, 10, 0, 0))
        create(:compliment, classroom: other_classroom, receiver: student,
                            given_at: Time.zone.local(2026, 4, 7, 10, 0, 0))
        create(:compliment, classroom: classroom, receiver: other_student,
                            given_at: Time.zone.local(2026, 4, 7, 10, 0, 0))

        create(:user_coupon,
               user: student,
               classroom: classroom,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 4, 6, 12, 0, 0))
        2.times do |index|
          create(:user_coupon,
                 user: student,
                 classroom: classroom,
                 status: :used,
                 issuance_basis: 'manual',
                 issued_at: Time.zone.local(2026, 4, 6, 13 + index, 0, 0),
                 used_at: Time.zone.local(2026, 4, 6, 15 + index, 0, 0))
        end
        create(:user_coupon,
               user: student,
               classroom: classroom,
               status: :used,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 4, 7, 12, 0, 0),
               used_at: Time.zone.local(2026, 4, 8, 13, 0, 0))
        create(:user_coupon,
               user: student,
               classroom: classroom,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 3, 30, 12, 0, 0),
               period_start_on: Date.new(2026, 3, 30))
        create(:user_coupon,
               user: student,
               classroom: classroom,
               status: :used,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 3, 30, 12, 0, 0),
               used_at: Time.zone.local(2026, 4, 9, 13, 0, 0),
               period_start_on: Date.new(2026, 3, 30))
        create(:user_coupon,
               user: student,
               classroom: classroom,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 4, 11, 12, 0, 0))
        create(:user_coupon,
               user: student,
               classroom: other_classroom,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 4, 7, 12, 0, 0))
        create(:user_coupon,
               user: other_student,
               classroom: classroom,
               issuance_basis: 'manual',
               issued_at: Time.zone.local(2026, 4, 7, 12, 0, 0))

        post public_student_login_path(student_login_token: classroom.student_login_token), params: {
          student_id: student.id,
          student_pin: '1234'
        }
        get dashboard_path
      end

      expect(response).to have_http_status(:ok)
      document = Nokogiri::HTML(response.body)

      expect(response.body).not_to include("#{classroom.name}에서 보낸 한 주를 살펴봐요.")
      expect(response.body).not_to include('오늘 받은 칭찬')
      expect(response.body).to include('지금까지 받은 칭찬')
      expect(response.body).to include('일주일 동안 받은 칭찬')
      expect(response.body).to include('일주일 동안 받은 쿠폰')
      expect(response.body).to include('일주일 동안 사용한 쿠폰')
      expect(document.at_css('[data-summary="total-praise"]')['data-count']).to eq('10')
      expect(document.at_css('[data-summary="weekly-praise"]')['data-count']).to eq('9')
      expect(document.at_css('[data-summary="held-coupons"]')['data-count']).to eq('3')
      expect(document.at_css('[data-summary="weekly-issued-coupons"]')['data-count']).to eq('4')
      expect(document.at_css('[data-summary="weekly-used-coupons"]')['data-count']).to eq('4')
      graph = document.at_css('svg[aria-label="월요일부터 금요일까지 받은 칭찬과 쿠폰 활동 그래프"]')
      expect(graph).to be_present
      scroll_region = graph.ancestors('div[role="region"]').first
      expect(scroll_region).to be_present
      expect(scroll_region["tabindex"]).to eq("0")
      expect(scroll_region["aria-label"]).to eq(I18n.t("dashboard.student.weekly_graph.scroll_region"))
      expect(graph.at_css('[data-graph-series="praise"]')['stroke']).to eq('#3b82f6')
      expect(graph.css('[data-graph-point="praise"]').count).to eq(5)
      expect(graph.css('[data-y-axis-tick]').map do |tick|
        tick['data-y-axis-tick']
      end).to contain_exactly('0', '2', '4', '6', '8')

      expected_activity = {
        '월' => %w[8 3 2],
        '화' => %w[0 1 0],
        '수' => %w[1 0 1],
        '목' => %w[0 0 1],
        '금' => %w[0 0 0]
      }
      expected_activity.each do |weekday, counts|
        graph_activity = document.at_css(%([data-graph-weekday="#{weekday}"]))

        expect([
                 graph_activity['data-praise-count'],
                 graph_activity['data-issued-coupon-count'],
                 graph_activity['data-used-coupon-count']
               ]).to eq(counts)
      end

      monday_activity = document.at_css('[data-graph-weekday="월"]')
      praise_point_x = monday_activity.at_css('[data-graph-point="praise"]')['cx'].to_f
      praise_point_y = monday_activity.at_css('[data-graph-point="praise"]')['cy'].to_f
      zero_y = graph.at_css('[data-grid-line="0"]')['y1'].to_f
      issued_stack = monday_activity.at_css('[data-coupon-marker-stack="issued"]')
      used_stack = monday_activity.at_css('[data-coupon-marker-stack="used"]')
      issued_markers = monday_activity.css('[data-coupon-marker="issued"]')
      used_markers = monday_activity.css('[data-coupon-marker="used"]')
      issued_bottom_marker = monday_activity.at_css('[data-coupon-marker="issued"][data-marker-index="0"]')
      used_bottom_marker = monday_activity.at_css('[data-coupon-marker="used"][data-marker-index="0"]')
      tuesday_issued_bottom_marker = document.at_css(
        '[data-graph-weekday="화"] [data-coupon-marker="issued"][data-marker-index="0"]'
      )

      marker_position = lambda do |node|
        node['transform'].scan(/-?\d+(?:\.\d+)?/).map(&:to_f)
      end
      issued_marker_positions = issued_markers.map { |node| marker_position.call(node) }
      used_marker_positions = used_markers.map { |node| marker_position.call(node) }
      issued_bottom_position = marker_position.call(issued_bottom_marker)
      used_bottom_position = marker_position.call(used_bottom_marker)
      tuesday_issued_bottom_position = marker_position.call(tuesday_issued_bottom_marker)

      expect(issued_stack['data-marker-count']).to eq('3')
      expect(used_stack['data-marker-count']).to eq('2')
      expect(issued_markers.size).to eq(3)
      expect(used_markers.size).to eq(2)

      expect(graph.at_css('symbol#issued-coupon-icon')).to be_present
      expect(graph.at_css('symbol#used-coupon-icon')).to be_present
      expect(issued_markers.map { |node| node.at_css('use')['href'] }).to all(eq('#issued-coupon-icon'))
      expect(used_markers.map { |node| node.at_css('use')['href'] }).to all(eq('#used-coupon-icon'))
      expect(issued_marker_positions.map(&:first)).to all(be < praise_point_x)
      expect(used_marker_positions.map(&:first)).to all(be > praise_point_x)
      expect(issued_marker_positions.map(&:first).uniq.size).to eq(1)
      expect(used_marker_positions.map(&:first).uniq.size).to eq(1)
      expect(issued_marker_positions.map(&:last).uniq.size).to eq(3)
      expect(used_marker_positions.map(&:last).uniq.size).to eq(2)
      expect(issued_bottom_position.last).to be < zero_y
      expect(used_bottom_position.last).to be < zero_y
      expect(issued_bottom_position.last).to eq(used_bottom_position.last)
      expect(issued_bottom_position.last).to eq(tuesday_issued_bottom_position.last)
      expect(issued_bottom_position.last).not_to eq(praise_point_y)

      expect(monday_activity.at_css('title').text).to include('받은 칭찬 8개', '받은 쿠폰 3개', '사용한 쿠폰 2개')
      expect(response.body).to include('2026.04.06 ~ 2026.04.10')
      expect(document.at_css('a[aria-label="이전 주 보기"]')['href']).to eq(dashboard_path(week_offset: -1))
      expect(document.at_css('a[aria-label="다음 주 보기"]')['href']).to eq(dashboard_path(week_offset: 1))
      expect(response.body).not_to include('선택한 주의 활동은 아직 없어요.')

      travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
        get dashboard_path, params: { week_offset: -1 }
      end

      previous_week_document = Nokogiri::HTML(response.body)
      expect(response.body).to include('2026.03.30 ~ 2026.04.03')
      expect(previous_week_document.at_css('[data-summary="total-praise"]')['data-count']).to eq('10')
      expect(previous_week_document.at_css('[data-summary="weekly-praise"]')['data-count']).to eq('0')
      expect(previous_week_document.at_css('[data-summary="weekly-issued-coupons"]')['data-count']).to eq('2')
      expect(previous_week_document.at_css('[data-summary="held-coupons"]')['data-count']).to eq('3')
    end

    it 'shows an empty state when the student has no weekday activity' do
      classroom = create(:classroom, name: '학생 교실')
      create(:classroom_membership, classroom: classroom, user: student, role: 'student')

      travel_to Time.zone.local(2026, 4, 8, 10, 0, 0) do
        post public_student_login_path(student_login_token: classroom.student_login_token), params: {
          student_id: student.id,
          student_pin: '1234'
        }
        get dashboard_path
      end

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('선택한 주의 활동은 아직 없어요.')
      expect(response.body).not_to include('새로운 칭찬과 쿠폰 기록을 기다려 볼까요?')
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('[data-summary="weekly-praise"]')['data-count']).to eq('0')
      expect(document.at_css('[data-summary="weekly-issued-coupons"]')['data-count']).to eq('0')
      expect(document.at_css('[data-summary="weekly-used-coupons"]')['data-count']).to eq('0')
      expect(document.css('[data-graph-weekday]').count).to eq(5)
      expect(document.css('[data-graph-date]').map do |date|
        date['data-graph-date']
      end).to contain_exactly('4/6', '4/7', '4/8', '4/9', '4/10')
      expect(document.css('[data-grid-line]').count).to eq(5)
      expect(document.css('[data-y-axis-tick]')).to be_empty
      expect(document.at_css('[data-graph-series="praise"]')).to be_nil
      expect(document.css('[data-graph-point="praise"]')).to be_empty
    end

    it 'redirects students without an active session classroom membership to student login' do
      sign_in student

      get dashboard_path

      expect(response).to redirect_to(new_student_session_path)
    end
  end
end
