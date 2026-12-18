require "rails_helper"

RSpec.describe "Classroom compliment king settings", type: :request do
  describe "PATCH /classrooms/:id" do
    let(:classroom) { create(:classroom) }
    let(:teacher) { create(:user, :teacher) }
    let!(:teacher_membership) { create(:classroom_membership, user: teacher, classroom: classroom, role: "teacher") }

    it "allows a classroom teacher to update weekly/monthly toggles" do
      sign_in teacher

      patch classroom_path(classroom), params: {
        classroom: {
          name: classroom.name,
          weekly_compliment_king_enabled: "1",
          monthly_compliment_king_enabled: "1"
        }
      }

      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.reload.weekly_compliment_king_enabled?).to eq(true)
      expect(classroom.monthly_compliment_king_enabled?).to eq(true)
      expect(classroom.daily_compliment_king_enabled?).to eq(true)
    end

    it "defaults both reward settings to disabled and allows them to be enabled independently of the kings" do
      sign_in teacher
      expect(Classroom.new).to have_attributes(weekly_compliment_reward_enabled: false, monthly_compliment_reward_enabled: false)
      expect(classroom).to have_attributes(weekly_compliment_reward_enabled: false, monthly_compliment_reward_enabled: false)

      get edit_classroom_path(classroom)
      document = Nokogiri::HTML(response.body)
      expect(document.at_css('input[type="checkbox"][name="classroom[weekly_compliment_reward_enabled]"]')).to be_present
      expect(document.at_css('input[type="checkbox"][name="classroom[monthly_compliment_reward_enabled]"]')).to be_present
      expect(response.body).to include("주간 칭찬 보상", "월간 칭찬 보상")

      patch classroom_path(classroom), params: { classroom: { weekly_compliment_reward_enabled: "1" } }
      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.reload).to have_attributes(weekly_compliment_reward_enabled: true, monthly_compliment_reward_enabled: false,
        weekly_compliment_king_enabled: false, monthly_compliment_king_enabled: false)

      patch classroom_path(classroom), params: { classroom: { weekly_compliment_reward_enabled: "0", monthly_compliment_reward_enabled: "1" } }
      expect(classroom.reload).to have_attributes(weekly_compliment_reward_enabled: false, monthly_compliment_reward_enabled: true,
        weekly_compliment_king_enabled: false, monthly_compliment_king_enabled: false)
    end

    it "allows a classroom teacher to update message policy" do
      sign_in teacher

      patch classroom_path(classroom), params: {
        classroom: {
          name: classroom.name,
          message_policy: "student_initiated"
        }
      }

      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.reload.message_policy).to eq("student_initiated")
    end

    it "shows the message management setting on edit" do
      sign_in teacher

      get edit_classroom_path(classroom)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("메시지 관리")
      expect(response.body).to include("message_policy")
      expect(response.body).to include("메시지 사용 안 함")
      expect(response.body).to include("답장만 허용")
      expect(response.body).to include("학생 먼저 메시지 허용")
    end

    it "rejects a student" do
      student = create(:user, :student)
      create(:classroom_membership, user: student, classroom: classroom, role: "student")
      sign_in student

      patch classroom_path(classroom),
        params: { classroom: { weekly_compliment_king_enabled: "1", weekly_compliment_reward_enabled: "1", monthly_compliment_reward_enabled: "1" } },
        as: :json

      expect(response).to have_http_status(:forbidden)
      expect(JSON.parse(response.body)).to eq("ok" => false, "error" => "not_authorized")
      expect(classroom.reload.weekly_compliment_king_enabled?).to eq(false)
      expect(classroom).to have_attributes(weekly_compliment_reward_enabled: false, monthly_compliment_reward_enabled: false)
    end
  end
end
