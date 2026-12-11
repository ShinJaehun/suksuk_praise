require "rails_helper"

RSpec.describe "UserCoupons#use", type: :request do
  include ActionView::RecordIdentifier

  describe "POST /users/:user_id/coupons/:id/use" do
    let(:student) { create(:user, :student) }
    let(:teacher) { create(:user, :teacher) }
    let(:classroom) { create(:classroom) }
    let!(:teacher_membership) { create(:classroom_membership, user: teacher, classroom: classroom, role: "teacher") }
    let!(:student_membership) { create(:classroom_membership, user: student, classroom: classroom, role: "student") }
    let!(:template) { create(:coupon_template, created_by: teacher, active: true, weight: 100) }
    let(:turbo_headers) { { "ACCEPT" => "text/vnd.turbo-stream.html" } }
    let!(:coupon) do
      create(
        :user_coupon,
        user: student,
        classroom: classroom,
        coupon_template: template,
        issued_by: teacher,
        status: :issued
      )
    end

    def json_body
      JSON.parse(response.body)
    end

    it "rejects a guest user before authorization" do
      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(coupon.reload).to be_issued
    end

    it "allows an admin to use a coupon" do
      admin = create(:user, :admin)
      sign_in admin

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.to change(CouponEvent, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(coupon.reload).to be_used
      expect(CouponEvent.last).to have_attributes(action: "used", actor: admin, user_coupon: coupon)
    end

    it "allows the classroom teacher to use a student's coupon" do
      sign_in teacher

      post use_user_coupon_path(student, coupon), as: :json

      expect(response).to have_http_status(:ok)
      expect(coupon.reload).to be_used
    end

    it "rejects a classroom teacher using an inactive student's coupon" do
      student_membership.inactive!
      sign_in teacher

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:forbidden)
      expect(coupon.reload).to be_issued
    end

    it "rejects an admin using an inactive student's coupon" do
      admin = create(:user, :admin)
      student_membership.inactive!
      sign_in admin

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:forbidden)
      expect(coupon.reload).to be_issued
    end

    it "returns conflict when the coupon has a pending use request" do
      request = create(
        :coupon_use_request,
        user_coupon: coupon,
        classroom: classroom,
        student: student,
        requested_by: student
      )
      sign_in teacher

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:conflict)
      expect(json_body).to eq("ok" => false, "error" => "pending_request")
      expect(coupon.reload).to be_issued
      expect(request.reload).to be_pending
    end

    it "rejects the owner student from directly using their coupon" do
      sign_in student

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:forbidden)
      expect(json_body).to eq("ok" => false, "error" => "not_authorized")
      expect(coupon.reload).to be_issued
    end

    it "rejects an unassigned school manager" do
      manager = create(:user, :teacher)
      create(:school_membership, :manager, school: classroom.school, user: manager)
      sign_in manager

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:forbidden)
      expect(json_body).to eq("ok" => false, "error" => "not_authorized")
      expect(coupon.reload).to be_issued
    end

    it "shows a use request button to the owner student" do
      sign_in student

      get classroom_student_path(classroom, student)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("사용요청")
      expect(response.body).not_to include("action=\"#{use_user_coupon_path(student, coupon)}\"")
      expect(response.body).to include(
        Turbo::StreamsChannel.signed_stream_name([ student, :student_coupons ])
      )
    end

    it "subscribes a classroom teacher to the recipient-specific managed coupon stream" do
      sign_in teacher

      get classroom_student_path(classroom, student)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(
        Turbo::StreamsChannel.signed_stream_name([ student, :managed_coupons, classroom, teacher ])
      )
    end

    it "shows a pending use request state to the owner student" do
      create(:coupon_use_request, user_coupon: coupon, classroom: classroom, student: student, requested_by: student)
      sign_in student

      get classroom_student_path(classroom, student)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("사용 요청 중")
    end

    it "keeps direct coupon use available to the classroom teacher" do
      sign_in teacher

      post use_user_coupon_path(student, coupon), as: :json

      expect(response).to have_http_status(:ok)
      expect(coupon.reload).to be_used
    end

    it "rejects another student" do
      other_student = create(:user, :student)
      sign_in other_student

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:forbidden)
      expect(json_body).to eq("ok" => false, "error" => "not_authorized")
      expect(coupon.reload).to be_issued
    end

    it "rejects a teacher outside the coupon classroom" do
      outsider = create(:user, :teacher)
      sign_in outsider

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:forbidden)
      expect(json_body).to eq("ok" => false, "error" => "not_authorized")
      expect(coupon.reload).to be_issued
    end

    it "returns 409 for an already used coupon" do
      sign_in teacher
      coupon.update!(status: :used, used_at: Time.zone.local(2026, 4, 7, 11, 0, 0))

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:conflict)
      expect(json_body["ok"]).to eq(false)
    end

    it "redirects an HTML already-used coupon request to the coupon owner page" do
      sign_in teacher
      coupon.update!(status: :used, used_at: Time.zone.local(2026, 4, 7, 11, 0, 0))

      expect {
        post use_user_coupon_path(student, coupon)
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(user_path(student))
    end

    it "creates a used event on success" do
      sign_in teacher

      expect {
        post use_user_coupon_path(student, coupon), as: :json
      }.to change(CouponEvent, :count).by(1)

      event = CouponEvent.order(:id).last

      expect(event).to have_attributes(action: "used", actor: teacher, user_coupon: coupon)
      expect(event.metadata["target_user_id"]).to eq(student.id)
    end

    it "redirects to the coupon owner page on HTML success" do
      sign_in teacher

      post use_user_coupon_path(student, coupon)

      expect(response).to redirect_to(user_path(student))
      expect(response).to have_http_status(:see_other)
      expect(coupon.reload).to be_used
    end

    it "returns turbo stream on success" do
      sign_in teacher

      expect {
        post use_user_coupon_path(student, coupon), headers: turbo_headers
      }.to change(CouponEvent, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(coupon.reload).to be_used
    end

    it "broadcasts student and managed coupon list updates after direct use" do
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to)
      sign_in teacher

      post use_user_coupon_path(student, coupon), headers: turbo_headers

      expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
        student,
        :student_coupons,
        hash_including(
          target: dom_id(student, :coupons),
          partial: "user_coupons/list",
          locals: hash_including(
            coupons: a_kind_of(ActiveRecord::Relation),
            user: student,
            viewer: student,
            pending_coupon_use_requests_by_coupon_id: {}
          )
        )
      )
      expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
        student,
        :managed_coupons,
        classroom,
        teacher,
        hash_including(
          target: dom_id(student, :coupons),
          partial: "user_coupons/list",
          locals: hash_including(
            coupons: a_kind_of(ActiveRecord::Relation),
            user: student,
            viewer: nil,
            pending_coupon_use_requests_by_coupon_id: {}
          )
        )
      )
    end

    it "keeps a successful use and attempts the managed broadcast when the student broadcast fails" do
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to) do |_student, stream, **_options|
        raise StandardError if stream == :student_coupons
      end
      sign_in teacher

      post use_user_coupon_path(student, coupon), as: :json

      expect(response).to have_http_status(:ok)
      expect(coupon.reload).to be_used
      expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
        student,
        :managed_coupons,
        classroom,
        teacher,
        hash_including(partial: "user_coupons/list")
      )
    end

    it "returns turbo stream conflict when the coupon is already used" do
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to)
      sign_in teacher
      coupon.update!(status: :used, used_at: Time.zone.local(2026, 4, 7, 11, 0, 0))

      expect {
        post use_user_coupon_path(student, coupon), headers: turbo_headers
      }.not_to change(CouponEvent, :count)

      expect(response).to have_http_status(:conflict)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(coupon.reload).to be_used
      expect(Turbo::StreamsChannel).not_to have_received(:broadcast_update_to)
    end
  end
end
