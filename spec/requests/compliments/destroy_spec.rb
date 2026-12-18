require "rails_helper"

RSpec.describe "Compliments#destroy", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ActionView::RecordIdentifier

  let(:classroom) { create(:classroom) }
  let(:student) { create(:user, :student, points: 3) }
  let(:teacher) { create(:user, :teacher) }
  let(:admin) { create(:user, :admin) }
  let(:latest) { create(:compliment, classroom: classroom, receiver: student, giver: teacher, given_at: Time.current) }
  let(:turbo_headers) { { "ACCEPT" => "text/vnd.turbo-stream.html" } }

  around do |example|
    travel_to(Time.zone.local(2026, 4, 7, 10)) do
      example.run
    end
  end

  before do
    create(:classroom_membership, classroom: classroom, user: student, role: "student")
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
  end

  it "shows the cancellation button for the same latest compliment on the four student pages only" do
    create(:compliment, classroom: classroom, receiver: student, giver: teacher, given_at: Time.current)
    latest_id = latest.id
    sign_in admin
    cancellation_id = dom_target(classroom, student, :compliment_cancellation)

    [
      classroom_student_path(classroom, student),
      dashboard_classroom_student_path(classroom, student),
      activity_classroom_student_path(classroom, student),
      classroom_student_messages_path(classroom, student)
    ].each do |path|
      get path

      expect(response).to have_http_status(:ok)
      form = Nokogiri::HTML(response.body).at_css("##{cancellation_id} form")
      expect(form).to be_present
      expect(form["action"]).to eq(classroom_student_compliment_path(classroom, student, latest_id))
      expect(form.at_css('input[name="_method"]')["value"]).to eq("delete")
      expect(form["data-turbo-confirm"]).to include("활동 메모")
    end

    get classroom_path(classroom)
    expect(response.body).not_to include(I18n.t("compliments.destroy.button"))
  end

  it "disables cancellation when there are no compliments today in the active classroom" do
    other_classroom = create(:classroom)
    create(:classroom_membership, classroom: other_classroom, user: student, role: "student", status: "inactive")
    yesterday = create(:compliment, classroom: classroom, receiver: student, given_at: Time.zone.today.beginning_of_day - 1.second)
    create(:compliment, classroom: other_classroom, receiver: student, given_at: Time.current)
    sign_in admin

    get classroom_student_path(classroom, student)

    cancellation_id = dom_target(classroom, student, :compliment_cancellation)
    button = Nokogiri::HTML(response.body).at_css("##{cancellation_id} button[disabled]")
    expect(button).to be_present
    expect(button.text).to eq(I18n.t("compliments.destroy.button"))

    expect do
      delete classroom_student_compliment_path(classroom, student, yesterday), as: :json
    end.not_to change(Compliment, :count)
    expect(response).to have_http_status(:conflict)
    expect(student.reload.points).to eq(3)
  end

  it "rejects a guest before authorization" do
    path = classroom_student_compliment_path(classroom, student, latest)

    expect { delete path, as: :json }.not_to change(Compliment, :count)
    expect(response).to have_http_status(:unauthorized)
    expect(student.reload.points).to eq(3)
  end

  it "hides the button and rejects direct requests from teachers, assigned managers, and students" do
    manager = create(:user, :teacher)
    create(:school_membership, :manager, user: manager, school: classroom.school)
    create(:classroom_membership, classroom: classroom, user: manager, role: "teacher")
    path = classroom_student_compliment_path(classroom, student, latest)

    [ teacher, manager, student ].each do |actor|
      sign_in actor
      get classroom_student_path(classroom, student)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(I18n.t("compliments.destroy.button"))

      expect { delete path, as: :json }.not_to change(Compliment, :count)
      expect(response).to have_http_status(:forbidden)
      expect(student.reload.points).to eq(3)
      sign_out actor
    end
  end

  it "cancels only the latest compliment, removes its notes, and leaves coupons and older records intact" do
    previous = create(:compliment, classroom: classroom, receiver: student, giver: teacher, given_at: Time.current)
    note = create(:student_activity_note, source: latest, author: teacher)
    older_note = create(:student_activity_note, source: previous, author: teacher)
    coupon = create(:user_coupon, classroom: classroom, user: student)
    coupon_event = create(:coupon_event, user_coupon: coupon, actor: teacher)
    coupon_note = create(:student_activity_note, source: coupon_event, author: teacher)
    coupon_attributes = coupon.attributes
    coupon_event_attributes = coupon_event.attributes
    sign_in admin

    expect do
      delete classroom_student_compliment_path(classroom, student, latest)
    end.to change(Compliment, :count).by(-1).and change { student.reload.points }.by(-1)

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(classroom_student_path(classroom, student))
    expect(Compliment.exists?(latest.id)).to eq(false)
    expect(Compliment.exists?(previous.id)).to eq(true)
    expect(StudentActivityNote.exists?(note.id)).to eq(false)
    expect(StudentActivityNote.exists?(older_note.id)).to eq(true)
    expect(coupon.reload.attributes).to eq(coupon_attributes)
    expect(coupon_event.reload.attributes).to eq(coupon_event_attributes)
    expect(StudentActivityNote.exists?(coupon_note.id)).to eq(true)
  end

  it "rejects a duplicate request without cancelling the next oldest compliment" do
    previous = create(:compliment, classroom: classroom, receiver: student, given_at: 1.minute.ago)
    path = classroom_student_compliment_path(classroom, student, latest)
    sign_in admin

    delete path, as: :json
    expect(response).to have_http_status(:ok)
    expect { delete path, as: :json }.not_to change(Compliment, :count)
    expect(response).to have_http_status(:conflict)
    expect(Compliment.exists?(previous.id)).to eq(true)
    expect(student.reload.points).to eq(2)
  end

  it "keeps the existing duplicate grant policy after a successful cancellation" do
    sign_in admin
    grant_path = classroom_compliments_path(classroom)
    grant_params = { compliment: { receiver_id: student.id } }

    post grant_path, params: grant_params, as: :json
    expect(response).to have_http_status(:created)
    granted = Compliment.find_by!(classroom: classroom, receiver: student)
    delete classroom_student_compliment_path(classroom, student, granted), as: :json
    expect(response).to have_http_status(:ok)

    post grant_path, params: grant_params, as: :json
    expect(response).to have_http_status(:created)
    expect { post grant_path, params: grant_params, as: :json }.not_to change(Compliment, :count)
    expect(response).to have_http_status(:conflict)
    expect(Compliment.where(classroom: classroom, receiver: student).count).to eq(1)
    expect(student.reload.points).to eq(4)
  end

  it "rejects earlier, yesterday, other student, and other classroom compliments" do
    another_student = create(:user, :student, points: 1)
    create(:classroom_membership, classroom: classroom, user: another_student, role: "student")
    another_classroom = create(:classroom)
    create(:classroom_membership, classroom: another_classroom, user: student, role: "student", status: "inactive")
    invalid_targets = [
      create(:compliment, classroom: classroom, receiver: student, given_at: 1.minute.ago),
      create(:compliment, classroom: classroom, receiver: student, given_at: 1.day.ago),
      create(:compliment, classroom: classroom, receiver: another_student, given_at: Time.current),
      create(:compliment, classroom: another_classroom, receiver: student, given_at: Time.current)
    ]
    latest
    sign_in admin

    invalid_targets.each do |target|
      expect do
        delete classroom_student_compliment_path(classroom, student, target), as: :json
      end.not_to change(Compliment, :count)
      expect(response).to have_http_status(:conflict)
    end
    expect(student.reload.points).to eq(3)
    expect(another_student.reload.points).to eq(1)
  end

  it "rejects a request when the student is no longer active in the classroom" do
    path = classroom_student_compliment_path(classroom, student, latest)
    classroom.classroom_memberships.find_by!(user: student).inactive!
    sign_in admin

    get classroom_student_path(classroom, student)
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include(I18n.t("compliments.destroy.button"))

    expect { delete path, as: :json }.not_to change(Compliment, :count)
    expect(response).to have_http_status(:not_found)
    expect(student.reload.points).to eq(3)
  end

  it "rejects cancellation when points are invalid without changing either the compliment or its notes" do
    note = create(:student_activity_note, source: latest)
    path = classroom_student_compliment_path(classroom, student, latest)
    sign_in admin

    [ 0, -1, nil ].each do |points|
      student.update!(points: points)
      expect { delete path, as: :json }.not_to change(Compliment, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)["error"]).to eq("invalid_points")
      expect(student.reload.points).to eq(points)
      expect(StudentActivityNote.exists?(note.id)).to eq(true)
    end
  end

  it "rolls back the deleted compliment and notes when decrementing points fails" do
    note = create(:student_activity_note, source: latest)
    sign_in admin
    allow_any_instance_of(User).to receive(:decrement!).and_raise(ActiveRecord::RecordInvalid.new(student))

    expect do
      delete classroom_student_compliment_path(classroom, student, latest), as: :json
    end.not_to change(Compliment, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(StudentActivityNote.exists?(note.id)).to eq(true)
    expect(student.reload.points).to eq(3)
  end

  it "revisits the same student dashboard and preserves its selected period and metric for Turbo" do
    path = dashboard_classroom_student_path(classroom, student, period: "month", metric: "compliments")
    sign_in admin

    delete classroom_student_compliment_path(classroom, student, latest),
      headers: turbo_headers.merge("HTTP_REFERER" => "http://www.example.com#{path}")

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(path)
    get path
    document = Nokogiri::HTML(response.body)
    expect(document.at_css('[data-summary="monthly-praise"]')["data-count"]).to eq("0")
    expect(document.at_css("##{dom_target(classroom, student, :compliment_cancellation)} button[disabled]")).to be_present
  end

  it "falls back to the current student's page for external and unrelated return URLs" do
    sign_in admin
    another_student = create(:user, :student)
    [
      "https://example.org#{activity_classroom_student_path(classroom, student)}",
      "http://www.example.com#{classroom_path(classroom)}",
      "http://www.example.com#{classroom_student_path(classroom, another_student)}"
    ].each do |referer|
      compliment = create(:compliment, classroom: classroom, receiver: student, given_at: Time.current)
      delete classroom_student_compliment_path(classroom, student, compliment), headers: { "HTTP_REFERER" => referer }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(classroom_student_path(classroom, student))
      expect(Compliment.exists?(compliment.id)).to eq(false)
    end
  end
end
